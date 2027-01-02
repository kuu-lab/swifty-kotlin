import CompilerCore
import Foundation

struct NativeObjectDependencies {
    enum Check: Equatable {
        case unverified(NativeObjectInventory.Unverified)
        case verified([String])
        case missing(library: String, symbol: String)
    }

    private struct Consumer {
        let library: String
        let objects: [String]
        let symbols: [String]
    }

    private var providers: [[String]] = []
    private var prelinked: [String] = []
    private var consumers: [Consumer] = []

    mutating func include(_ manifest: LibraryManifest, root: URL, partitions: [String], prelinkedObject: String? = nil) {
        guard manifest.formatVersion == 2, !partitions.isEmpty, manifest.objects?.count == partitions.count else {
            return
        }
        if manifest.libraryKind == "stdlib" {
            providers.append(partitions)
            if let prelinkedObject { prelinked.append(prelinkedObject) }
        } else if let symbols = manifest.requiredNativeStdlibSymbols, !symbols.isEmpty {
            consumers.append(Consumer(library: root.lastPathComponent, objects: partitions, symbols: symbols))
        }
    }

    func check(
        emitted: [String],
        inventory: ([String]) throws -> NativeObjectInventory
    ) -> Check {
        guard providers.count == 1, let provider = providers.first else { return .unverified(.noSingleProvider) }
        guard !emitted.isEmpty || !consumers.isEmpty else { return .unverified(.noReceipt) }
        do {
            let paths = provider + prelinked + consumers.flatMap(\.objects) + emitted
            let scan = try inventory(paths)
            var available = try scan.summary(of: provider).definitions
            if !prelinked.isEmpty {
                let selected = try scan.summary(of: prelinked)
                available = available.filter { selected.definitions[$0.key] != nil }
            }
            for consumer in consumers.sorted(by: { $0.library < $1.library }) {
                let actual = try scan.summary(of: consumer.objects).required
                let recorded = Set(consumer.symbols.map { Data($0.utf8) })
                guard recorded.isSubset(of: actual) else { return .unverified(.inconsistentReceipt) }
                let missing = recorded.filter { available[$0] == nil }
                if let symbol = missing.min(by: { $0.lexicographicallyPrecedes($1) }) {
                    return .missing(library: consumer.library, symbol: String(decoding: symbol, as: UTF8.self))
                }
            }
            let required = try scan.summary(of: emitted).required.filter { available[$0] != nil }
            return .verified(required.sorted { $0.lexicographicallyPrecedes($1) }.map { String(decoding: $0, as: UTF8.self) })
        } catch let reason as NativeObjectInventory.Unverified {
            return .unverified(reason)
        } catch {
            return .unverified(.inspectionFailed)
        }
    }

    func validate(
        emitted: [String], ctx: CompilationContext, bindings: @autoclosure () -> LLVMCAPIBindings?
    ) throws -> [String]? {
        let result = check(emitted: emitted) { paths in
            guard let bindings = bindings() else { throw NativeObjectInventory.Unverified.toolUnavailable }
            return try NativeObjectInventory.inspect(paths, target: ctx.options.target, bindings: bindings)
        }
        switch result {
        case .verified(let symbols):
            return symbols
        case .unverified:
            return nil
        case let .missing(library, symbol):
            ctx.diagnostics.error(
                "KSWIFTK-LIB-0041",
                "The selected Native stdlib does not define '\(symbol)' required by '\(library)'. Rebuild '\(library)' against this stdlib.",
                range: nil
            )
            throw CompilerPipelineError.outputUnavailable
        }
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
