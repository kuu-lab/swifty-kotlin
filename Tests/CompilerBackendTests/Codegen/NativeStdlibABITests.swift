@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

@Suite
struct NativeStdlibABITests {
    private typealias Inventory = NativeObjectInventory
    private typealias Check = NativeObjectDependencies.Check

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable() != nil))
    func definitionsKeepRealTypesAndAliasesButExcludeCallerPlaceholders() throws {
        let llvm = try #require(LLVMCAPIBindings.loadUsable())
        let context = try #require(llvm.createContext())
        defer { llvm.disposeContext(context) }
        let module = try #require(llvm.createModule(name: "definitions", context: context))
        defer { llvm.disposeModule(module) }
        let layout = "e-m:e-i64:64-n8:16:32:64-S128"
        layout.withCString { llvm.setDataLayoutFn(module, $0) }
        let word = try #require(llvm.int64Type(context: context))
        let pointer = try #require(llvm.pointerType(word))
        let actual = try #require(llvm.functionType(returnType: word, parameters: [word, pointer], isVarArg: false))
        let placeholder = try #require(llvm.functionType(
            returnType: word, parameters: [word, word, word, word, pointer], isVarArg: false
        ))
        _ = try #require(llvm.addFunction(module: module, name: "address", functionType: placeholder))
        let entry = try #require(llvm.addFunction(module: module, name: "entry", functionType: actual))
        let block = try #require(llvm.appendBasicBlock(context: context, function: entry, name: "entryBlock"))
        let builder = try #require(llvm.createBuilder(context: context))
        defer { llvm.disposeBuilder(builder) }
        llvm.positionBuilder(builder, at: block)
        _ = try #require(llvm.buildRet(builder, value: llvm.getParam(function: entry, index: 0)))
        let slot = try #require(llvm.addGlobal(module: module, type: word, name: "slot"))
        llvm.setInitializer(slot, value: llvm.constInt(word, value: 7))
        typealias AddAlias = @convention(c) (
            OpaquePointer?, OpaquePointer?, UInt32, OpaquePointer?, UnsafePointer<CChar>?
        ) -> OpaquePointer?
        let addAlias = try #require(llvm.nativeSymbolResolver.optional("LLVMAddAlias2", as: AddAlias.self))
        _ = try #require(addAlias(module, actual, 0, entry, "alternate"))
        _ = try #require(addAlias(module, word, 0, slot, "otherSlot"))
        let definitions = try #require(llvm.nativeDefinitions(module))
        #expect(definitions.layout == layout)
        #expect(definitions.signatures["address"] == nil)
        let function = try #require(definitions.signatures["entry"])
        #expect(function.hasPrefix("function 0 0 i64 (i64, "))
        #expect(definitions.signatures["alternate"] == function)
        #expect(definitions.signatures["slot"] == "global 0 0 8 0 i64")
        #expect(definitions.signatures["otherSlot"] == definitions.signatures["slot"])
        llvm.setThreadLocal(slot)
        #expect(llvm.nativeDefinitions(module)?.signatures["slot"] != definitions.signatures["slot"])
    }

    @Test
    func physicalSpellingUsesModuleMangling() {
        typealias Definitions = LLVMCAPIBindings.NativeDefinitions
        #expect(Definitions.physicalName("helper", layout: "e-m:o-i64:64") == "_helper")
        #expect(Definitions.physicalName("_helper", layout: "e-m:e-i64:64") == "_helper")
        #expect(Definitions.physicalName("\u{1}helper", layout: "e-m:o-i64:64") == "helper")
        #expect(Definitions.physicalName("helper", layout: "e-m:w-i64:64") == nil)
    }

    private struct Fixture {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        var provider: URL { root.appendingPathComponent("stdlib.kklib") }
        var caller: URL { root.appendingPathComponent("consumer.kklib") }
        var slot: String { provider.appendingPathComponent("stdlib.o").path }
        var main: String { caller.appendingPathComponent("main.o").path }
        var other: String { caller.appendingPathComponent("other.o").path }
        var body: URL { caller.appendingPathComponent("inline-kir/1.kirbin") }
        let layout = "e-m:e-i64:64"
        let entry = "function 0 0 i64 (i64, ptr)"
        let global = "global 0 0 8 0 i64"
        let content = "deferred payload"

        func create() throws {
            try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: body.deletingLastPathComponent(), withIntermediateDirectories: true)
            for path in [slot, main, other] { try Data(path.utf8).write(to: URL(fileURLWithPath: path)) }
            try Data(content.utf8).write(to: body)
        }

        func manifest(_ fields: [String: Any], objects: [String]) throws -> LibraryManifest {
            var json = fields
            json["formatVersion"] = 2
            json["moduleName"] = "Fixture"
            json["sourceVarargStorageABI"] = "array-v1"
            json["inlineKIRDir"] = "inline-kir"
            json["objects"] = objects.map { URL(fileURLWithPath: $0).lastPathComponent }
            return try JSONDecoder().decode(LibraryManifest.self, from: JSONSerialization.data(withJSONObject: json))
        }

        func selection(
            digest: Any? = nil, required: [String] = ["entry"], function: String? = nil,
            data: String? = nil, dataLayout: String? = nil, missing: Bool = false
        ) throws -> NativeObjectDependencies {
            var result = NativeObjectDependencies()
            var signatures = ["entry": function ?? entry, "internal": entry, "optional": entry]
            if !missing { signatures["slot"] = data ?? global }
            let abi = try NativeStdlibABI(layout: dataLayout ?? layout, paths: [slot], signatures: signatures)
            let hash = try #require(try abi.write(in: provider))
            let stdlib = try manifest(["libraryKind": "stdlib", "nativeStdlibABI": hash], objects: [slot])
            result.include(stdlib, root: provider, partitions: [slot])
            if let digest {
                let manifest = try manifest(
                    ["requiredNativeStdlibSymbols": required, "nativeStdlibABI": digest], objects: [main, other]
                )
                result.include(manifest, root: caller, partitions: [main, other])
            }
            return result
        }

        func inventory(missing: Bool = false) -> Inventory {
            var definitions: [Inventory.Symbol] = [
                .init(name: "entry", linkage: .weak), .init(name: "internal", linkage: .strong),
                .init(name: "optional", linkage: .strong),
            ]
            if !missing { definitions.append(.init(name: "slot", linkage: .strong)) }
            return Inventory(records: [
                slot: definitions,
                main: [.init(name: "entry", linkage: .required), .init(name: "runtime", linkage: .required),
                       .init(name: "optional", linkage: .optional), .init(name: "internal", linkage: .required)],
                other: [.init(name: "internal", linkage: .weak)],
                "/new.o": [],
            ])
        }

        func capture() throws -> String {
            let inline = NativeInlineReferences()
            for name in ["slot", "internal", "runtime"] { inline.collect(name) }
            inline.finishFile(body.lastPathComponent, path: body.path, content: content)
            let result = try selection().check(emitted: [main, other], inline: inline) { _ in inventory() }
            guard case let .verified(symbols, abi) = result else { throw NativeStdlibABI.Invalid.receipt }
            let receipt = try #require(abi)
            #expect(symbols == ["entry"])
            #expect(receipt.signatures == ["entry": entry, "slot": global])
            #expect(receipt.inlineDependencies == ["slot"])
            #expect(receipt.unavailable.isEmpty)
            return try #require(try receipt.write(in: caller))
        }
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable().flatMap { Inventory.matchingTool(for: $0) } != nil))
    func actualPartitionedObjectsUseStrongProviderTypeAndResolveCallerDefinitions() throws {
        let llvm = try #require(LLVMCAPIBindings.loadUsable())
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let target = TargetTriple.hostDefault()
        let recorder = NativeProviderABIRecorder()
        let paths = [f.slot, f.provider.appendingPathComponent("strong.o").path]
        try CodegenCriticalSection.withLinuxLLVMProcessLock(target: target) {
            let triple = try #require(llvm.defaultTargetTriple())
            let machine = try #require(llvm.createTargetMachine(triple: triple, optLevel: .O2))
            defer { llvm.disposeTargetMachine(machine) }
            for (index, path) in paths.enumerated() {
                let context = try #require(llvm.createContext())
                defer { llvm.disposeContext(context) }
                let module = try #require(llvm.createModule(name: "part", context: context))
                defer { llvm.disposeModule(module) }
                llvm.setTarget(module, triple: triple)
                try #require(llvm.applyTargetMachine(machine, to: module))
                let type = try #require(index == 0 ? llvm.int8Type(context: context) : llvm.int64Type(context: context))
                let value = try #require(llvm.addGlobal(module: module, type: type, name: "slot"))
                if index == 0 { llvm.setWeakAnyLinkage(value) }
                llvm.setInitializer(value, value: llvm.constInt(type, value: 7))
                try #require(llvm.optimizeModule(module, targetMachine: machine, optLevel: .O2) == nil)
                recorder.record(module: module, bindings: llvm, outputPath: path)
                try #require(llvm.emitObject(targetMachine: machine, module: module, outputPath: path) == nil)
            }
        }
        let abi = try #require(recorder.finish(paths: paths, target: target, bindings: llvm))
        let name = try #require(LLVMCAPIBindings.NativeDefinitions.physicalName("slot", layout: abi.layout))
        #expect(abi.signatures[name] == f.global)
        let digest = try #require(try abi.write(in: f.provider))
        let provider = try f.manifest(["libraryKind": "stdlib", "nativeStdlibABI": digest], objects: paths)
        var inputs = NativeObjectDependencies()
        inputs.include(provider, root: f.provider, partitions: paths)
        let clang = CommandRunner.resolveExecutable("clang", fallback: "/usr/bin/clang")
        let source = f.root.appendingPathComponent("caller.c")
        for (path, code) in [
            (f.main, "extern long slot; extern long bridge(void); long readSlot(void) { return slot + bridge(); }"),
            (f.other, "__attribute__((weak)) long bridge(void) { return 1; }"),
        ] {
            try code.write(to: source, atomically: true, encoding: .utf8)
            _ = try CommandRunner.run(executable: clang, arguments: ["-c", source.path, "-o", path])
        }
        let result = inputs.check(emitted: [f.main, f.other]) { paths in
            try Inventory.inspect(paths, target: target, bindings: llvm)
        }
        guard case let .verified(symbols, abi) = result else { throw NativeStdlibABI.Invalid.receipt }
        #expect(symbols == [name])
        #expect(abi?.signatures == [name: f.global])
    }

    @Test
    func checksDirectAndDeferredDependenciesAcrossProviderChanges() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let digest = try f.capture()
        try Data("different provider object".utf8).write(to: URL(fileURLWithPath: f.slot))
        for output in [[], ["/new.o"]] {
            let compatible = try f.selection(digest: digest)
            #expect(compatible.check(emitted: output) { _ in f.inventory() } == .verified([]))
            let changed = try f.selection(digest: digest, function: "function 0 0 i64 (i64, i64, ptr)")
            let entry = Check.incompatible(library: "consumer.kklib", symbol: "entry")
            #expect(changed.check(emitted: output) { _ in f.inventory() } == entry)
            let different = try f.selection(digest: digest, dataLayout: "e-m:e-i64:32")
            #expect(different.check(emitted: output) { _ in f.inventory() } == entry)
            let altered = try f.selection(digest: digest, data: "global 0 0 4 0 i32")
            let slot = Check.incompatible(library: "consumer.kklib", symbol: "slot")
            #expect(altered.check(emitted: output) { _ in f.inventory() } == slot)
            let missing = try f.selection(digest: digest, missing: true)
            let absent = Check.missing(library: "consumer.kklib", symbol: "slot")
            #expect(missing.check(emitted: output) { _ in f.inventory(missing: true) } == absent)
        }
    }

    @Test
    func inconsistentSymbolOnlyReceiptCannotHideAnotherCallersChangedABI() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let digest = try f.capture()
        var inputs = try f.selection(digest: digest, function: "function 0 0 i64 ()")
        let stale = try f.manifest(["requiredNativeStdlibSymbols": ["noLongerRequired"]], objects: ["/legacy.o"])
        inputs.include(stale, root: f.root.appendingPathComponent("a.kklib"), partitions: ["/legacy.o"])
        var records = f.inventory().records
        records["/legacy.o"] = []
        let result = inputs.check(emitted: []) { _ in Inventory(records: records) }
        #expect(result == .incompatible(library: "consumer.kklib", symbol: "entry"))
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable().flatMap { Inventory.matchingTool(for: $0) } != nil))
    func libraryCacheRequiresCurrentObjectAndInlineReceipts() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let digest = try f.capture()
        let providerHash = try NativeStdlibABI.hash(f.provider.appendingPathComponent("native-stdlib-abi.json").path)
        try """
        {"formatVersion":2,"libraryKind":"stdlib","moduleName":"Stdlib","objects":["stdlib.o"],"nativeStdlibABI":"\(providerHash)"}
        """.write(to: f.provider.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try """
        {"formatVersion":2,"moduleName":"Caller","sourceVarargStorageABI":"array-v1","objects":["main.o","other.o"],
         "inlineKIRDir":"inline-kir","requiredNativeStdlibSymbols":["entry"],"nativeStdlibABI":"\(digest)"}
        """.write(to: f.caller.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        var options = CompilerOptions(
            moduleName: "Relay", inputs: [], outputPath: f.root.appendingPathComponent("out").path,
            emit: .library, searchPaths: [f.caller.path], target: .hostDefault(), includeStdlib: false,
            stdlibLibraryPath: f.provider.path, allowDefaultStdlibLibrary: false
        )
        let stable = incrementalEnvironmentFingerprint(for: options)
        #expect(!stable.isEmpty)
        #expect(incrementalEnvironmentFingerprint(for: options) == stable)
        let consumerABI = f.caller.appendingPathComponent("native-stdlib-abi.json")
        let providerABI = f.provider.appendingPathComponent("native-stdlib-abi.json")
        for path in [f.body, URL(fileURLWithPath: f.main), consumerABI, providerABI] {
            let bytes = try Data(contentsOf: path)
            let time = try #require(FileManager.default.attributesOfItem(atPath: path.path)[.modificationDate] as? Date)
            try Data(repeating: 1, count: bytes.count).write(to: path)
            try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: path.path)
            let stale = incrementalEnvironmentFingerprint(for: options)
            #expect(stale != stable)
            #expect(stale != incrementalEnvironmentFingerprint(for: options))
            try bytes.write(to: path)
            #expect(incrementalEnvironmentFingerprint(for: options) == stable)
        }
        try FileManager.default.removeItem(at: consumerABI)
        #expect(incrementalEnvironmentFingerprint(for: options) != stable)
        options.target = .wasmWASI
        #expect(incrementalEnvironmentFingerprint(for: options).isEmpty)
    }

    @Test
    func selectedPrelinkedObjectMustMatchItsReceipt() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let combined = f.provider.appendingPathComponent("combined.o")
        try Data("prelinked".utf8).write(to: combined)
        let abi = try NativeStdlibABI(layout: f.layout, paths: [f.slot], signatures: ["entry": f.entry])
        let digest = try #require(try abi.write(in: f.provider))
        let manifest = try f.manifest([
            "libraryKind": "stdlib", "nativeStdlibABI": digest,
            "nativePrelinkedObjectDigest": try NativeStdlibABI.hash(combined.path),
        ], objects: [f.slot])
        var inputs = NativeObjectDependencies()
        inputs.include(manifest, root: f.provider, partitions: [f.slot], prelinkedObject: combined.path)
        var records = f.inventory().records
        records[combined.path] = records[f.slot]
        let scan = Inventory(records: records)
        let result = inputs.check(emitted: [f.main, f.other]) { _ in scan }
        guard case let .verified(symbols, _) = result else { throw NativeStdlibABI.Invalid.receipt }
        #expect(symbols == ["entry"])
        #expect(inputs.hasCurrentReceipts)
        try Data("different object".utf8).write(to: combined)
        #expect(!inputs.hasCurrentReceipts)
        let invalid = inputs.check(emitted: [f.main, f.other]) { _ in scan }
        #expect(invalid == .invalidReceipt(library: "stdlib.kklib"))
    }

    @Test
    func malformedOrStaleReceiptsDoNotBecomeLegacy() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.root) }
        try f.create()
        let digest = try f.capture()
        let invalid = Check.invalidReceipt(library: "consumer.kklib")
        let nullField = try f.selection(digest: NSNull())
        #expect(nullField.check(emitted: []) { _ in f.inventory() } == invalid)
        let missingDirect = try f.selection(digest: digest, required: [])
        #expect(missingDirect.check(emitted: []) { _ in f.inventory() } == invalid)
        let inputs = try f.selection(digest: digest)
        try Data("stale".utf8).write(to: f.body)
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == invalid)
        try Data(f.content.utf8).write(to: f.body)
        try Data("modified".utf8).write(to: URL(fileURLWithPath: f.other))
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == invalid)
        try Data(f.other.utf8).write(to: URL(fileURLWithPath: f.other))
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == .verified([]))
        let receipt = f.caller.appendingPathComponent("native-stdlib-abi.json")
        try Data("{}".utf8).write(to: receipt)
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == invalid)
        try FileManager.default.removeItem(at: receipt)
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == invalid)
        let unavailable = inputs.check(emitted: []) { _ in throw Inventory.Unverified.toolUnavailable }
        #expect(unavailable == .unverified(.toolUnavailable))
        try FileManager.default.removeItem(at: f.provider.appendingPathComponent("native-stdlib-abi.json"))
        #expect(inputs.check(emitted: []) { _ in f.inventory() } == .invalidReceipt(library: "stdlib.kklib"))
    }
}
