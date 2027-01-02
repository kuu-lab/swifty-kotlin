@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

@Suite
struct NativeObjectDependenciesTests {
    private typealias Inventory = NativeObjectInventory

    private func manifest(_ fields: String) throws -> LibraryManifest {
        let text = """
        {"formatVersion":2,"moduleName":"Test","sourceVarargStorageABI":"array-v1","objects":["objects/x.o"]\(fields)}
        """
        return try JSONDecoder().decode(LibraryManifest.self, from: Data(text.utf8))
    }

    private func selection(
        symbols: [String]? = nil, prelinked: String? = nil
    ) throws -> NativeObjectDependencies {
        var result = NativeObjectDependencies()
        let provider = try manifest(#","libraryKind":"stdlib""#)
        result.include(
            provider, root: URL(fileURLWithPath: "/stdlib.kklib"),
            partitions: ["/provider.o"], prelinkedObject: prelinked
        )
        let fields = try symbols.map { names in
            ",\"requiredNativeStdlibSymbols\":" + String(decoding: try JSONEncoder().encode(names), as: UTF8.self)
        } ?? ""
        result.include(
            try manifest(fields), root: URL(fileURLWithPath: "/caller.kklib"), partitions: ["/caller.o"]
        )
        return result
    }

    @Test
    func capturesOnlyActualRequiredStdlibReferences() throws {
        let inputs = try selection(prelinked: "/combined.o")
        let result = inputs.check(emitted: ["/first.o", "/second.o"]) { paths in
            #expect(paths == ["/provider.o", "/combined.o", "/first.o", "/second.o"])
            let defined = ["owned", "combinedOnly", "internal", "optional", "weak", "private"]
            return Inventory(records: [
                "/provider.o": [
                    .init(name: "owned", linkage: .strong), .init(name: "internal", linkage: .common),
                    .init(name: "optional", linkage: .strong), .init(name: "weak", linkage: .weak),
                    .init(name: "private", linkage: .local),
                ],
                "/combined.o": defined.map { .init(name: $0, linkage: .strong) },
                "/first.o": defined.map { .init(name: $0, linkage: $0 == "optional" ? .optional : .required) },
                "/second.o": [.init(name: "internal", linkage: .weak)],
            ])
        }
        #expect(result == .verified(["owned", "weak"]))
    }

    @Test
    func checksSelectedProviderBeforePublicationOrLink() throws {
        let inputs = try selection(symbols: ["owned"], prelinked: "/combined.o")
        for emitted in [[], ["/new.o"]] {
            for missing in [false, true] {
                let result = inputs.check(emitted: emitted) { paths in
                    #expect(paths == ["/provider.o", "/combined.o", "/caller.o"] + emitted)
                    return Inventory(records: [
                        "/provider.o": [.init(name: "owned", linkage: .strong)],
                        "/combined.o": [.init(name: missing ? "other" : "owned", linkage: .strong)],
                        "/caller.o": [.init(name: "owned", linkage: .required)],
                        "/new.o": [.init(name: "unrelated", linkage: .required)],
                    ])
                }
                #expect(result == (missing ? .missing(library: "caller.kklib", symbol: "owned") : .verified([])))
            }
        }
    }

    @Test
    func legacyAndUnsupportedInputsAreExplicitlyUnverified() throws {
        let legacy = try selection()
        let result = legacy.check(emitted: []) { _ in
            Issue.record("Unexpected inventory for a legacy caller")
            return Inventory(records: [:])
        }
        #expect(result == .unverified(.noReceipt))
        let current = try selection(symbols: ["needed"])
        let unsupported = current.check(emitted: []) { _ in throw Inventory.Unverified.toolUnavailable }
        #expect(unsupported == .unverified(.toolUnavailable))
        let stale = current.check(emitted: []) { _ in
            Inventory(records: ["/provider.o": [], "/caller.o": [.init(name: "changed", linkage: .required)]])
        }
        #expect(stale == .unverified(.inconsistentReceipt))
        let foreign = try manifest(#","libraryKind":"unknown","requiredNativeStdlibSymbols":["unused"]"#)
        #expect(foreign.requiredNativeStdlibSymbols == nil)
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable().flatMap { Inventory.matchingTool(for: $0) } != nil))
    func rejectedManifestCannotReuseTheIncrementalFingerprint() throws {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: library) }
        let manifest = library.appendingPathComponent("manifest.json")
        try Data("{}".utf8).write(to: manifest)
        let options = CompilerOptions(moduleName: "Client", inputs: [], outputPath: "Client.kklib",
            emit: .library, searchPaths: [library.path], target: .hostDefault())
        #expect(NativeObjectDependencies.incrementalFingerprint(for: options).isEmpty)
        let file = try FileHandle(forWritingTo: manifest)
        try file.truncate(atOffset: UInt64(LinkLibraryManifest.maximumBytes) + 1)
        try file.close()
        let first = NativeObjectDependencies.incrementalFingerprint(for: options)
        #expect(first.contains { $0.hasPrefix("native-stdlib-abi=unreadable:") })
        #expect(first != NativeObjectDependencies.incrementalFingerprint(for: options))
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable().flatMap { Inventory.matchingTool(for: $0) } != nil))
    func verifiesOnlyTheSelectedManifestObjects() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("selected: " + UUID().uuidString)
        let provider = root.appendingPathComponent("stdlib.kklib")
        let consumer = root.appendingPathComponent("consumer.kklib")
        let fm = FileManager.default
        defer { try? fm.removeItem(at: root) }
        let clang = CommandRunner.resolveExecutable("clang", fallback: "/usr/bin/clang")
        func compile(_ text: String, in directory: URL, to name: String = "x.o") throws {
            let dir = directory.appendingPathComponent("objects")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let source = dir.appendingPathComponent("file.c")
            try text.write(to: source, atomically: true, encoding: .utf8)
            _ = try CommandRunner.run(executable: clang, arguments: ["-c", source.path, "-o", dir.appendingPathComponent(name).path])
        }
        try compile("int provided(void) { return 1; }", in: provider)
        try compile("extern int provided(void); int use(void) { return provided(); }", in: consumer)
        let providerManifest = #"{"formatVersion":2,"libraryKind":"stdlib","objects":["objects/x.o"]}"#
        try providerManifest.write(to: provider.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let target = TargetTriple.hostDefault()
        let name = target.vendor == "apple" ? "_provided" : "provided"
        func check(_ paths: [String], emitted: [String]) throws -> NativeObjectDependencies.Check {
            let inputs = try LinkPhase().discoverLibraryLinkInputs(searchPaths: paths, target: target)
            return inputs.dependencies.check(emitted: emitted) { objects in
                try Inventory.inspect(objects, target: target, bindings: bindings)
            }
        }
        #expect(try check([provider.path], emitted: [consumer.appendingPathComponent("objects/x.o").path]) == .verified([name]))
        let consumerManifest = """
        {"formatVersion":2,"moduleName":"Client","sourceVarargStorageABI":"array-v1",
         "objects":["objects/x.o"],"requiredNativeStdlibSymbols":["\(name)"]}
        """
        try consumerManifest.write(to: consumer.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let paths = [provider.path, consumer.path]
        #expect(try check(paths, emitted: []) == .verified([]))
        try compile("int provided(void) { return 2; }", in: provider, to: "unselected.o")
        try compile("int unrelated(void) { return 3; }", in: provider)
        #expect(try check(paths, emitted: []) == .missing(library: "consumer.kklib", symbol: name))
    }
}
