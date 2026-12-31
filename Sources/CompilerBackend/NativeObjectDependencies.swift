import CompilerCore
import Foundation

struct NativeObjectDependencies {
    enum Check: Equatable {
        case unverified(NativeObjectInventory.Unverified)
        case verified([String], abi: NativeStdlibABI? = nil)
        case missing(library: String, symbol: String)
        case incompatible(library: String, symbol: String)
        case invalidReceipt(library: String)
    }

    private struct Artifact {
        let root: URL
        let manifest: LibraryManifest
        let objects: [String]
        var library: String { root.lastPathComponent }

        func abi(prelinkedObject: String? = nil) throws -> NativeStdlibABI? {
            guard manifest.hasNativeStdlibABI else { return nil }
            if let prelinkedObject {
                guard let digest = manifest.nativePrelinkedObjectDigest,
                      try NativeStdlibABI.hash(prelinkedObject) == digest else {
                    throw NativeStdlibABI.Invalid.receipt
                }
            }
            return try NativeStdlibABI.read(
                in: root, digest: manifest.nativeStdlibABIDigest, paths: objects, inlineDir: manifest.inlineKIRDir
            )
        }
    }

    private var providers: [Artifact] = []
    private var prelinked: [String] = []
    private var consumers: [Artifact] = []

    mutating func include(_ manifest: LibraryManifest, root: URL, partitions: [String], prelinkedObject: String? = nil) {
        guard manifest.formatVersion == 2, !partitions.isEmpty, manifest.objects?.count == partitions.count else {
            return
        }
        let entry = Artifact(root: root, manifest: manifest, objects: partitions)
        if manifest.libraryKind == "stdlib" {
            providers.append(entry)
            if let prelinkedObject { prelinked.append(prelinkedObject) }
        } else if manifest.isCurrentProjectArtifact,
                  manifest.hasNativeStdlibABI || manifest.requiredNativeStdlibSymbols?.isEmpty == false {
            consumers.append(entry)
        }
    }

    static func incrementalFingerprint(for options: CompilerOptions) -> [String] {
        guard !options.target.isWasm, options.emit == .library || options.emit == .executable,
              options.stdlibOnly || !options.effectiveLibrarySearchPaths.isEmpty,
              let bindings = LLVMCAPIBindings.loadUsable(),
              let tool = NativeObjectInventory.matchingTool(for: bindings),
              let signature = IncrementalEnvironmentFingerprint.signature(of: tool) else { return [] }
        let capability = "native-stdlib-abi-v1=\(signature)"
        if options.stdlibOnly { return [capability] }
        guard let inputs = try? LinkPhase().discoverLibraryLinkInputs(
            searchPaths: options.effectiveLibrarySearchPaths, target: options.target
        ) else { return [capability, "native-stdlib-abi=unreadable:\(UUID())"] }
        let dependencies = inputs.dependencies
        guard dependencies.providers.count == 1,
              options.emit == .library || !dependencies.consumers.isEmpty else { return [] }
        if dependencies.hasCurrentReceipts { return [capability] }
        return [capability, "native-stdlib-abi=unreadable:\(UUID())"]
    }

    var hasCurrentReceipts: Bool {
        do {
            for provider in providers { _ = try provider.abi(prelinkedObject: prelinked.first) }
            for consumer in consumers { _ = try consumer.abi() }
            return true
        } catch {
            return false
        }
    }

    func check(
        emitted: [String],
        inline: NativeInlineReferences? = nil,
        inventory: ([String]) throws -> NativeObjectInventory
    ) -> Check {
        guard providers.count == 1, let provider = providers.first else { return .unverified(.noSingleProvider) }
        guard !emitted.isEmpty || !consumers.isEmpty else { return .unverified(.noReceipt) }
        do {
            let paths = provider.objects + prelinked + consumers.flatMap(\.objects) + emitted
            let scan = try inventory(paths)
            var available = try scan.summary(of: provider.objects).definitions
            let abi: NativeStdlibABI?
            do {
                abi = try provider.abi(prelinkedObject: prelinked.first)
            } catch {
                return .invalidReceipt(library: provider.library)
            }
            if let abi, !abi.inlineDependencies.isEmpty || !abi.unavailable.isEmpty
                || !abi.signatures.keys.allSatisfy({ available[Data($0.utf8)] != nil }) {
                return .invalidReceipt(library: provider.library)
            }
            if !prelinked.isEmpty {
                let selected = try scan.summary(of: prelinked)
                available = available.filter { selected.definitions[$0.key] != nil }
            }
            var inconsistentReceipt = false
            for consumer in consumers.sorted(by: { $0.library < $1.library }) {
                let actual = try scan.summary(of: consumer.objects).required
                guard let failure = verify(consumer, actual: actual, available: available, provider: abi) else { continue }
                if case .unverified(.inconsistentReceipt) = failure {
                    inconsistentReceipt = true
                } else {
                    return failure
                }
            }
            if inconsistentReceipt { return .unverified(.inconsistentReceipt) }
            let summary = try scan.summary(of: emitted)
            let direct = summary.required.filter { available[$0] != nil }
                .sorted { $0.lexicographicallyPrecedes($1) }.map { String(decoding: $0, as: UTF8.self) }
            guard let abi, !emitted.isEmpty else { return .verified(direct) }
            let deferred = inline?.selected(layout: abi.layout) { name in
                available[name] != nil && summary.definitions[name] == nil
            }
            let required = Set(direct).union(deferred?.names ?? [])
            guard !required.isEmpty else { return .verified(direct) }
            let signatures = Dictionary(uniqueKeysWithValues: required.compactMap { name in
                abi.signatures[name].map { (name, $0) }
            })
            return .verified(direct, abi: try NativeStdlibABI(
                layout: abi.layout, paths: emitted, signatures: signatures,
                inlineDependencies: Array(deferred?.names ?? []), inlineFiles: deferred?.hashes ?? [:],
                unavailable: Array(required.subtracting(signatures.keys))
            ))
        } catch let reason as NativeObjectInventory.Unverified {
            return .unverified(reason)
        } catch {
            return .unverified(.inspectionFailed)
        }
    }

    private func verify(
        _ consumer: Artifact, actual: Set<Data>, available: [Data: NativeObjectInventory.Linkage],
        provider: NativeStdlibABI?
    ) -> Check? {
        let invalid = Check.invalidReceipt(library: consumer.library)
        guard let symbols = consumer.manifest.requiredNativeStdlibSymbols else { return invalid }
        let recorded = Set(symbols.map { Data($0.utf8) })
        guard recorded.isSubset(of: actual) else {
            return consumer.manifest.hasNativeStdlibABI ? invalid : .unverified(.inconsistentReceipt)
        }
        let abi: NativeStdlibABI?
        do { abi = try consumer.abi() } catch { return invalid }
        let required = recorded.union((abi?.inlineDependencies ?? []).map { Data($0.utf8) })
        if let abi {
            let names = Set(abi.signatures.keys.map { Data($0.utf8) }).union(abi.unavailable.map { Data($0.utf8) })
            guard names == required, recorded == actual.intersection(required),
                  recorded.count == symbols.count, !required.isEmpty else { return invalid }
        }
        for key in required.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            let name = String(decoding: key, as: UTF8.self)
            guard available[key] != nil else { return .missing(library: consumer.library, symbol: name) }
            if let abi, let provider, let expected = abi.signatures[name],
               abi.layout != provider.layout || expected != provider.signatures[name] {
                return .incompatible(library: consumer.library, symbol: name)
            }
        }
        return nil
    }

    func validate(
        emitted: [String], inline: NativeInlineReferences? = nil, ctx: CompilationContext,
        bindings: @autoclosure () -> LLVMCAPIBindings?
    ) throws -> (symbols: [String], abi: NativeStdlibABI?)? {
        let result = check(emitted: emitted, inline: inline) { paths in
            guard let bindings = bindings() else { throw NativeObjectInventory.Unverified.toolUnavailable }
            return try NativeObjectInventory.inspect(paths, target: ctx.options.target, bindings: bindings)
        }
        switch result {
        case let .verified(symbols, abi):
            return (symbols, abi)
        case .unverified:
            return nil
        case let .missing(library, symbol):
            ctx.diagnostics.error(
                "KSWIFTK-LIB-0041",
                "The selected Native stdlib does not define '\(symbol)' required by '\(library)'. Rebuild '\(library)' against this stdlib.",
                range: nil
            )
        case let .incompatible(library, symbol):
            ctx.diagnostics.error(
                "KSWIFTK-LIB-0042",
                "The Native stdlib ABI for '\(symbol)' has changed. Rebuild '\(library)' against the selected stdlib.",
                range: nil
            )
        case let .invalidReceipt(library):
            ctx.diagnostics.error(
                "KSWIFTK-LIB-0043",
                "The Native ABI receipt for '\(library)' is missing, invalid, or stale. Rebuild '\(library)'.",
                range: nil
            )
        }
        throw CompilerPipelineError.outputUnavailable
    }
}

extension NativeObjectInventory {
    struct Summary {
        var definitions: [Data: Linkage] = [:]
        var required: Set<Data> = []
    }

    func summary(of paths: [String]) throws -> Summary {
        var result = Summary()
        for path in paths {
            guard let symbols = records[path] else { throw Unverified.invalidOutput }
            for symbol in symbols {
                let name = Data(symbol.name.utf8)
                switch symbol.linkage {
                case .local, .optional:
                    break
                case .required:
                    result.required.insert(name)
                case .strong:
                    result.definitions[name] = .strong
                case .common:
                    if result.definitions[name] != .strong { result.definitions[name] = .common }
                case .weak:
                    if result.definitions[name] == nil { result.definitions[name] = .weak }
                }
            }
        }
        result.required.subtract(result.definitions.keys)
        return result
    }
}
