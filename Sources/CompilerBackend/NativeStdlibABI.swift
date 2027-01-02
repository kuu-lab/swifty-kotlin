import CompilerCore
import Foundation

struct NativeStdlibABI: Codable, Equatable {
    let version: Int
    let layout: String
    let objects: [String]
    let signatures: [String: String]
    let inlineDependencies: [String]
    let inlineFiles: [String: String]
    let unavailable: [String]

    enum Invalid: Error { case receipt }
    private static let fileName = "native-stdlib-abi.json"
    private static let maximumSize = 32 * 1024 * 1024

    init(
        layout: String, paths: [String], signatures: [String: String], inlineDependencies: [String] = [],
        inlineFiles: [String: String] = [:], unavailable: [String] = []
    ) throws {
        version = 1
        self.layout = layout
        objects = try paths.map(Self.hash)
        self.signatures = signatures
        self.inlineDependencies = Set(inlineDependencies).sorted()
        self.inlineFiles = inlineFiles
        self.unavailable = Set(unavailable).sorted()
    }

    static func hash(_ path: String) throws -> String {
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        guard let hash = FileFingerprint.sha256Hex(fileDescriptor: handle.fileDescriptor) else { throw Invalid.receipt }
        return hash
    }

    func write(in root: URL) throws -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maximumSize, inlineFiles.count <= 16384 else { return nil }
        let url = root.appendingPathComponent(Self.fileName)
        try bytes.write(to: url, options: .atomic)
        return FileFingerprint.compute(for: url.path, contents: bytes).contentHash
    }

    static func read(in root: URL, digest: String?, paths: [String], inlineDir: String? = nil) throws -> Self {
        let url = root.appendingPathComponent(fileName)
        guard let digest, digest.utf8.count == 64,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular
        else { throw Invalid.receipt }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: maximumSize + 1), bytes.count <= maximumSize,
              FileFingerprint.compute(for: url.path, contents: bytes).contentHash == digest
        else { throw Invalid.receipt }
        let abi = try JSONDecoder().decode(Self.self, from: bytes)
        guard abi.version == 1, !abi.layout.isEmpty, abi.layout.utf8.count <= 4096,
              LLVMCAPIBindings.NativeDefinitions.physicalName("x", layout: abi.layout) != nil,
              abi.objects == (try paths.map(hash)),
              abi.signatures.allSatisfy({ !$0.key.isEmpty && validDescriptor($0.value) }),
              abi.unavailable == Set(abi.unavailable).sorted(),
              Set(abi.unavailable).isDisjoint(with: abi.signatures.keys),
              abi.inlineDependencies == Set(abi.inlineDependencies).sorted(),
              abi.inlineFiles.isEmpty == abi.inlineDependencies.isEmpty
        else { throw Invalid.receipt }
        if !abi.inlineFiles.isEmpty {
            guard inlineDir == "inline-kir", abi.inlineFiles.count <= 16384 else { throw Invalid.receipt }
            let directory = root.appendingPathComponent("inline-kir")
            let fm = FileManager.default
            let info = try fm.attributesOfItem(atPath: directory.path)
            guard info[.type] as? FileAttributeType == .typeDirectory else { throw Invalid.receipt }
            for (name, hash) in abi.inlineFiles {
                guard name.hasSuffix(".kirbin"), !name.contains("/"), !name.utf8.contains(0) else { throw Invalid.receipt }
                let path = directory.appendingPathComponent(name).path
                let attrs = try fm.attributesOfItem(atPath: path)
                guard attrs[.type] as? FileAttributeType == .typeRegular,
                      try Self.hash(path) == hash else { throw Invalid.receipt }
            }
        }
        return abi
    }

    private static func validDescriptor(_ value: String) -> Bool {
        guard value.utf8.count <= 4200 else { return false }
        let isFunction = value.hasPrefix("function ")
        let count = isFunction ? 3 : 5
        let fields = value.split(separator: " ", maxSplits: count, omittingEmptySubsequences: false)
        guard fields.count == count + 1, !fields[count].isEmpty,
              fields[1 ..< count].allSatisfy({ UInt32($0) != nil }) else { return false }
        if isFunction { return fields[count].contains("(") && fields[count].hasSuffix(")") }
        return fields[0] == "global" && (fields[4] == "0" || fields[4] == "1")
    }
}

final class NativeProviderABIRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var modules: [String: LLVMCAPIBindings.NativeDefinitions] = [:]

    func record(module: LLVMCAPIBindings.LLVMModuleRef, bindings: LLVMCAPIBindings, outputPath: String) {
        guard let definitions = bindings.nativeDefinitions(module) else { return }
        let url = URL(fileURLWithPath: outputPath)
        let path = url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent).standardizedFileURL.path
        lock.lock()
        modules[path] = definitions
        lock.unlock()
    }

    func finish(paths: [String], target: TargetTriple, bindings: LLVMCAPIBindings) -> NativeStdlibABI? {
        lock.lock()
        let snapshots = modules
        lock.unlock()
        guard snapshots.count == paths.count, let layout = snapshots.values.first?.layout,
              snapshots.values.allSatisfy({ $0.layout == layout }),
              let inventory = try? NativeObjectInventory.inspect(paths, target: target, bindings: bindings),
              let available = try? inventory.summary(of: paths).definitions else { return nil }
        var signatures: [String: String] = [:]
        var unsupported: Set<String> = []
        for path in paths {
            guard let module = snapshots[path], let records = inventory.records[path] else { return nil }
            for symbol in records where available[Data(symbol.name.utf8)] == symbol.linkage {
                guard let signature = module.signatures[symbol.name],
                      signatures[symbol.name].map({ $0 == signature }) ?? true else {
                    unsupported.insert(symbol.name)
                    continue
                }
                signatures[symbol.name] = signature
            }
        }
        for name in unsupported { signatures.removeValue(forKey: name) }
        return try? NativeStdlibABI(layout: layout, paths: paths, signatures: signatures)
    }
}

final class NativeInlineReferences {
    private var pending: Set<String> = []
    private var files: [String: (names: Set<String>, digest: String)] = [:]

    func collect(_ name: String) {
        if !name.isEmpty { pending.insert(name) }
    }

    func finishFile(_ fileName: String, path: String, content: String) {
        if pending.isEmpty {
            files.removeValue(forKey: fileName)
        } else {
            let digest = FileFingerprint.compute(for: path, contents: Data(content.utf8)).contentHash
            files[fileName] = (pending, digest)
            pending = []
        }
    }

    func selected(layout: String, include: (Data) -> Bool) -> (names: Set<String>, hashes: [String: String]) {
        var names: Set<String> = []
        var hashes: [String: String] = [:]
        for (file, references) in files {
            for raw in references.names {
                guard let name = LLVMCAPIBindings.NativeDefinitions.physicalName(raw, layout: layout),
                      include(Data(name.utf8)) else { continue }
                names.insert(name)
                hashes[file] = references.digest
            }
        }
        return (names, hashes)
    }
}
