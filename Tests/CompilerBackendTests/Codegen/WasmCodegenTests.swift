@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct WasmCodegenTests {
    let interner = StringInterner()

    @Test
    func everyEmittedHelperCaseLabelIsRegistered() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/CompilerBackend/Wasm/WasmEmitter+Runtime.swift"),
            encoding: .utf8
        )
        var labels: [String] = []
        var insideLabel = false
        for line in source.split(separator: "\n") {
            if line.hasPrefix("        case \"") { insideLabel = true }
            guard insideLabel else { continue }
            let quoted = line.split(separator: "\"", omittingEmptySubsequences: false)
            labels += quoted.indices.filter { $0 % 2 == 1 }.map { String(quoted[$0]) }
            insideLabel = !line.hasSuffix(":")
        }
        #expect(labels.count > 500)
        #expect(labels.filter { !WasmRuntimeHelpers.isEmittedHelperName($0) } == [])
    }

    @Test
    func targetTripleClassifiesWasm() {
        #expect(TargetTriple.wasmWASI.isWasm)
        #expect(TargetTriple.wasmWASI.isWASI)
        #expect(!TargetTriple.wasmWASI.isWasmJS)
        #expect(TargetTriple.wasmJS.isWasm)
        #expect(TargetTriple.wasmJS.isWasmJS)
        #expect(!TargetTriple.wasmJS.isWASI)
        #expect(!TargetTriple.hostDefault().isWasm)
        #expect(TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasip1", osVersion: nil).isWASI)
        #expect(TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi-p2", osVersion: nil).isWASI)
    }

    @Test
    func callableVisibilityRegistrationIsNotStubbed() throws {
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let handle = arena.appendExpr(.intLiteral(1))
        let visibility = arena.appendExpr(.intLiteral(3))
        let body: [KIRInstruction] = [
            .constValue(result: handle, value: .intLiteral(1)),
            .constValue(result: visibility, value: .intLiteral(3)),
            .call(
                callee: interner.intern("__kk_kcallable_set_visibility"),
                arguments: [handle, visibility], result: nil, canThrow: false
            ),
            .returnUnit,
        ]
        let declaration = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        for target in [TargetTriple.wasmWASI, .wasmJS] {
            let wasm = try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
                target: target, diagnostics: nil
            )
            #expect(wasm.stubbedCallees == [])
        }
    }

    @Test
    func tripleAllocationPreservesThreeIndependentSlotsAndNominalType() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID {
            let id = arena.appendExpr(.unit)
            body.append(.constValue(result: id, value: .intLiteral(value)))
            return id
        }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }

        // Allocate two valid tuple objects and then read all their payload
        // slots. The second allocation must not overwrite the first's third
        // component, and both objects must retain Triple's nominal identity.
        let first = call("__kk_triple_new", [integer(11), integer(22), integer(33)])
        let second = call("__kk_triple_new", [integer(44), integer(55), integer(66)])
        let token = integer((WasmRuntimeHelpers.stableNominalTypeID("kotlin.Triple") << 9) | 6)
        var checks = [
            call("kk_op_is", [first, token]),
            call("kk_op_is", [second, token]),
        ]
        for (object, expected) in [(first, [11, 22, 33]), (second, [44, 55, 66])] {
            for (callee, value) in zip(["__kk_triple_first", "__kk_triple_second", "__kk_triple_third"], expected) {
                checks.append(call("kk_op_eq", [call(callee, [object]), integer(Int64(value))]))
            }
        }
        var result = integer(1)
        for check in checks {
            result = call("kk_bitwise_and", [result, check])
        }
        body.append(.returnValue(result))
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "checkLayout", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        try #require(wasm.stubbedCallees.isEmpty)
        let script = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const wasi = new WASI({ version: "preview1", args: [], env: {} });
        const { instance } = await WebAssembly.instantiate(
          fs.readFileSync(process.argv[2]), { wasi_snapshot_preview1: wasi.wasiImport }
        );
        wasi.initialize(instance);
        console.log(instance.exports.checkLayout().toString());
        """
        let output = try runUnderNode(wasm.bytes, script: script)
        let run = try #require(output)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n")
    }

    @Test
    func stableNominalTypeIDMatchesKnownFNV1aVector() {
        #expect(WasmRuntimeHelpers.stableNominalTypeID("example.Foo") == 9_193_440_343_185_695)
    }

    private func makeHelloModule() -> (KIRModule, SymbolID) {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let s = arena.appendExpr(.unit)
        let strExpr = KIRExprKind.stringLiteral(interner.intern("wasm hello"))
        let call = KIRInstruction.call(callee: interner.intern("__kk_println_raw"), arguments: [s], result: nil, canThrow: false)
        let body: [KIRInstruction] = [
            .constValue(result: s, value: strExpr),
            call,
            .returnUnit,
        ]
        let function = KIRFunction(
            symbol: mainSymbol,
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])],
            arena: arena
        )
        return (module, mainSymbol)
    }

    @Test
    func wasmLibraryExportsAndMaterializesNonInlineDefaultArgumentBodies() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = directory.appendingPathComponent("DefaultFixture")
        func lower(_ source: String, options: CompilerOptions) throws -> CompilationContext {
            let diagnostics = DiagnosticEngine()
            let sourceManager = SourceManager()
            let interner = StringInterner()
            let ctx = CompilationContext(options: options, sourceManager: sourceManager,
                                         diagnostics: diagnostics, interner: interner)
            _ = sourceManager.addFile(path: options.moduleName + ".kt", contents: Data(source.utf8), origin: .user)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try SemaPhase().run(ctx)
            try BuildKIRPhase().run(ctx)
            try LoweringPhase().run(ctx)
            try #require(!diagnostics.hasError, Comment(rawValue: String(describing: diagnostics.diagnostics)))
            return ctx
        }
        let producer = try lower("""
            package tinydefaults
            private fun seed(n: Int): Int = n + 3
            fun score(a: Int = 2, b: Int = seed(a)): Int = a * 10 + b
            fun longScore(a: Long = 7L): Long = a + 1L
            """, options: CompilerOptions(
                moduleName: "DefaultFixture", inputs: [], outputPath: base.path,
                emit: .library, target: .wasmWASI, includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
        try CodegenPhase().run(producer)
        let library = base.appendingPathExtension("kklib")
        let metadata = try #require(IndexedMetadataFile(data: Data(contentsOf: library.appendingPathComponent("metadata.bin"))))
        var defaultLinks: [String: Int] = [:]
        for (name, parameterCount) in [("score", 3), ("longScore", 2)] {
            let record = try #require(metadata.entries.first { $0.record.fqName == "tinydefaults." + name }?.record)
            let link = try #require(record.defaultStubExternalLinkName)
            let path = library.appendingPathComponent("inline-kir")
                .appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: link))
            try #require(FileManager.default.fileExists(atPath: path.path))
            let body = try Data(contentsOf: path)
            #expect(!body.isEmpty)
            defaultLinks[link] = parameterCount
        }

        let consumer = try lower("""
            import tinydefaults.score
            import tinydefaults.longScore
            fun result1(): Int = score()
            fun result2(): Int = score(7)
            fun result3(): Int = score(b = 9)
            fun result4(): Int = score(5, 6)
            fun result5(): Long = longScore()
            fun result6(): Long = longScore(11L)
            """, options: CompilerOptions(
                moduleName: "DefaultConsumer", inputs: [], outputPath: directory.appendingPathComponent("consumer").path,
                emit: .executable, searchPaths: [library.path], target: .wasmWASI,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
        let sema = try #require(consumer.sema)
        let kir = try #require(consumer.kir)
        let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
            if case let .function(function) = decl { return function }
            return nil
        }
        for (link, parameterCount) in defaultLinks {
            let thunk = try #require(functions.first {
                sema.symbols.externalLinkNameIfKnown(for: $0.symbol) == link
            })
            #expect(thunk.params.count == parameterCount)
            // Imported thunks are real executable bodies, not metadata-only
            // declarations: they must evaluate defaults and invoke the callee.
            #expect(thunk.body.contains { instruction in
                if case .call = instruction { return true }
                return false
            })
        }
    }

    @Test
    func emitsValidModuleSkeleton() throws {
        let (module, entry) = makeHelloModule()
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: nil,
            entrySymbol: entry,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        // Magic + version.
        #expect(Array(result.bytes[0..<8]) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
        let text = String(decoding: result.bytes, as: UTF8.self)
        #expect(text.contains("_start"))
        #expect(text.contains("main"))
        #expect(text.contains("fd_write"))
        #expect(text.contains("proc_exit"))
        #expect(result.stubbedCallees.isEmpty)
    }

    @Test
    func emitsLoopAndBranchIntervals() throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let i = arena.appendExpr(.unit)
        let one = arena.appendExpr(.unit)
        let sum = arena.appendExpr(.unit)
        let cond = arena.appendExpr(.unit)
        let three = arena.appendExpr(.unit)
        let loop: Int32 = 10
        let done: Int32 = 11
        let body: [KIRInstruction] = [
            .constValue(result: i, value: .intLiteral(0)),
            .constValue(result: sum, value: .intLiteral(0)),
            .label(loop),
            .binary(op: .add, lhs: i, rhs: one, result: i),
            .binary(op: .equal, lhs: i, rhs: three, result: cond),
            .constValue(result: one, value: .intLiteral(1)),
            .constValue(result: three, value: .intLiteral(3)),
            .jumpIfEqual(lhs: cond, rhs: one, target: done),
            .jump(loop),
            .label(done),
            .returnUnit,
        ]
        let function = KIRFunction(
            symbol: mainSymbol,
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])],
            arena: arena
        )
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: nil,
            entrySymbol: mainSymbol,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(Array(result.bytes[0..<8]) == [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00])
    }

    @Test
    func stubsUnresolvedCalleesAndReports() throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let arg = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: arg, value: .intLiteral(1)),
            .call(
                callee: interner.intern("kk_some_missing_runtime_fn"),
                arguments: [arg],
                result: nil,
                canThrow: false
            ),
            .returnUnit,
        ]
        let function = KIRFunction(
            symbol: mainSymbol,
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])],
            arena: arena
        )
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: nil,
            entrySymbol: mainSymbol,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(result.stubbedCallees.contains("kk_some_missing_runtime_fn"))
    }

    @Test
    func signedIntConsoleOverloadDistinguishesNumericWordsFromReferences() throws {
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let name = interner.intern("println")
        func overload(_ type: TypeID) -> SymbolID {
            let symbol = symbols.define(
                kind: .function, name: name, fqName: ["kotlin", "io", "println"].map(interner.intern),
                declSite: nil, visibility: .public
            )
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [type], returnType: types.unitType), for: symbol)
            return symbol
        }
        let typed = overload(types.intType)
        let erased = overload(types.anyType)
        let routing = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: types, isWASI: true
        )
        // The context only routes here; actual helper emission is exercised
        // below once emitModule has initialized globals and WASI imports.
        routing.helperIndexByName["__kk_wasm_println_int/1"] = 41
        routing.helperIndexByName["__kk_println_any/1"] = 42
        func route(_ symbol: SymbolID, _ argumentType: TypeID) -> Int? {
            guard case let .emittedHelper(index) = routing.resolveCallee(
                name: "println", symbol: symbol, argumentCount: 1, argumentTypes: [argumentType]
            ) else { return nil }
            return index
        }
        // The small isolated module cannot reproduce the full stdlib heap
        // placement. Verify that the typed and erased calls no longer share
        // the route, then execute representative ordinary values in Node.
        let typedRoute = try #require(route(typed, types.intType))
        let erasedRoute = try #require(route(erased, types.anyType))
        #expect(typedRoute != erasedRoute)
        let main = SymbolID(rawValue: 123)
        let value = arena.appendExpr(.unit)
        let text = arena.appendExpr(.unit)
        let boxed = arena.appendExpr(.unit)
        func write(_ symbol: SymbolID, _ argument: KIRExprID) -> KIRInstruction {
            .call(symbol: symbol, callee: name, arguments: [argument], result: nil,
                  canThrow: false, thrownResult: nil)
        }
        var body: [KIRInstruction] = [
            .constValue(result: value, value: .intLiteral(872_415_232)),
            write(typed, value),
            .constValue(result: value, value: .intLiteral(-2_147_483_648)),
            write(typed, value),
            .constValue(result: value, value: .intLiteral(42)),
            .call(callee: interner.intern("kk_box_int"), arguments: [value], result: boxed, canThrow: false),
            write(erased, boxed),
            .constValue(result: text, value: .stringLiteral(interner.intern("kotlin.Metadata"))),
            write(erased, text),
        ]
        func hashInt(_ value: Int64) -> KIRExprID {
            arena.appendExpr(.intLiteral(value))
        }
        func hashCall(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args,
                              result: result, canThrow: false))
            return result
        }
        func array(_ values: [Int64]) -> KIRExprID {
            let storage = hashCall("kk_array_new", [hashInt(Int64(values.count))])
            for (index, value) in values.enumerated() {
                _ = hashCall("kk_array_set", [storage, hashInt(Int64(index)), hashInt(value)])
            }
            return storage
        }
        let max = Int64(Int32.max)
        let list = hashCall("__kk_list_of", [array([max]), hashInt(1)])
        let set = hashCall("__kk_set_of", [array([max, max - 1]), hashInt(2)])
        let map = hashCall("__kk_hash_map_of", [array([1, 2]), array([max, max]), hashInt(2)])
        for (collection, expected) in [(list, Int64(-2_147_483_618)), (set, -3), (map, -5)] {
            let hash = hashCall("kk_any_member_hashCode", [collection])
            // Compare the raw result before println can normalize its width.
            body.append(write(typed, hashCall("kk_structural_eq", [hash, hashInt(expected)])))
        }

        let root = hashCall("__kk_array_list_of", [array([1, 7, 8, 9]), hashInt(4)])
        let view = hashCall("kk_list_subList", [root, hashInt(1), hashInt(3)])
        let direct = hashCall("__kk_list_of", [array([7, 8]), hashInt(2)])
        let nested = hashCall("kk_list_subList", [view, hashInt(1), hashInt(2)])
        body.append(write(typed, hashCall("kk_structural_eq", [view, direct])))
        body.append(write(typed, hashCall("kk_structural_eq", [direct, view])))
        body.append(write(typed, hashCall("kk_structural_eq", [
            hashCall("kk_any_member_hashCode", [view]), hashInt(1186),
        ])))
        body.append(write(typed, hashCall("kk_structural_eq", [
            hashCall("kk_any_member_hashCode", [nested]), hashInt(39),
        ])))
        _ = hashCall("__kk_mutable_list_set", [root, hashInt(2), hashInt(9)])
        body.append(write(typed, hashCall("kk_structural_eq", [view, direct])))
        body.append(write(typed, hashCall("kk_structural_eq", [
            hashCall("kk_any_member_hashCode", [view]), hashInt(1187),
        ])))
        _ = hashCall("__kk_mutable_list_add", [root, hashInt(10)])
        let staleType = WasmRuntimeHelpers.stableNominalTypeID("kotlin.ConcurrentModificationException")
        let staleToken = hashInt(Int64(bitPattern: UInt64(staleType) << 9 | 6))
        for (name, args) in [
            ("kk_any_member_hashCode", [view]),
            ("kk_any_member_equals", [direct, view]),
        ] {
            let thrown = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args,
                              result: nil, canThrow: true, thrownResult: thrown))
            body.append(write(typed, hashCall("kk_op_is", [thrown, staleToken])))
        }
        body.append(.returnUnit)
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: types,
            entrySymbol: main, target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(emission.stubbedCallees.isEmpty)
        if let run = try runUnderNode(emission.bytes) {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "872415232\n-2147483648\n42\nkotlin.Metadata\n1\n1\n1\n1\n1\n1\n1\n0\n1\n1\n1\n")
        }
    }

    func nodePath() -> String? {
        let env = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for dir in env.split(separator: ":") {
            let candidate = "\(dir)/node"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        for candidate in ["/opt/homebrew/bin/node", "/usr/local/bin/node"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    @Test
    func runsHelloUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let (module, entry) = makeHelloModule()
        let bytes = try emit(module, entry: entry)
        let run = try runUnderNode(bytes)
        #expect(run?.status == 0)
        #expect(run?.stdout.contains("wasm hello") == true)
    }

    @Test
    func wasiMonotonicReadingsUseOneRealClockAndSaturateUnsignedReadings() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        func reading(_ name: String, id: Int32, bridge: String, args: [KIRExprID]) -> KIRDeclID {
            let result = arena.appendExpr(.unit)
            var body: [KIRInstruction] = []
            if id == 1 {
                let prefix = arena.appendExpr(.unit)
                body.append(.constValue(result: prefix, value: .stringLiteral(interner.intern("x"))))
            }
            body += [
                .call(callee: interner.intern(bridge), arguments: args, result: result, canThrow: false),
                .returnValue(result),
            ]
            return arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: [], body: body)))
        }
        let functions = [
            reading("markReading", id: 1, bridge: "__kk_time_source_monotonic_mark_now",
                    args: [arena.appendExpr(.intLiteral(0))]),
            reading("elapsedReading", id: 2, bridge: "__kk_time_mark_now_reading_nanos", args: []),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: functions)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(wasm.stubbedCallees.isEmpty)
        let runner = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        import { setTimeout } from "node:timers/promises";
        const binary = fs.readFileSync(process.argv[2]);
        const wasi = new WASI({ version: "preview1", args: [], env: {} });
        const { instance: host } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: wasi.wasiImport });
        wasi.initialize(host);
        const before = host.exports.markReading();
        await setTimeout(10);
        console.log(host.exports.elapsedReading() > before);

        let counter = 0;
        let memory;
        const bridgeImports = { ...wasi.wasiImport, clock_time_get(id, precision, out) {
          if (id !== 1 || precision !== 1n || out % 8 !== 0) throw new Error("clock contract");
          const values = [0n, 123n, 0x7fffffffffffffffn, 0xffffffffffffffffn];
          if (counter >= values.length) return 1;
          new DataView(memory.buffer).setBigUint64(out, values[counter++], true);
          return 0;
        }};
        const { instance: fake } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: bridgeImports });
        memory = fake.exports.memory;
        console.log(fake.exports.markReading().toString());
        console.log(fake.exports.elapsedReading().toString());
        console.log(fake.exports.markReading().toString());
        console.log(fake.exports.elapsedReading().toString());
        try { fake.exports.markReading(); console.log("missed failure"); }
        catch (error) { console.log(error instanceof WebAssembly.RuntimeError); }
        """
        let output = try runUnderNode(wasm.bytes, script: runner)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "true\n0\n123\n9223372036854775807\n9223372036854775807\ntrue\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil
        )
        #expect(Set(js.stubbedCallees) == ["__kk_time_source_monotonic_mark_now", "__kk_time_mark_now_reading_nanos"])
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("clock_time_get"))

        let (helloModule, helloEntry) = makeHelloModule()
        let hello = try emit(helloModule, entry: helloEntry)
        #expect(!String(decoding: hello, as: UTF8.self).contains("clock_time_get"))
    }

    @Test
    func wasiRandomSeedUsesAllHostBytesAndStopsOnHostError() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let result = arena.appendExpr(.unit)
        let bridge = "__kk_random_seed_entropy"
        let body: [KIRInstruction] = [
            .call(callee: interner.intern(bridge), arguments: [], result: result, canThrow: false),
            .returnValue(result),
        ]
        let reading = arena.appendDecl(
            .function(makeFunction(symbol: SymbolID(rawValue: 1), name: "readSeed", params: [], body: body))
        )
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [reading])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil
        )
        #expect(wasm.stubbedCallees.isEmpty)
        let runner = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const binary = fs.readFileSync(process.argv[2]);
        const wasi = new WASI({ version: "preview1", args: [], env: {} });
        let memory, pointer, expected;
        let calls = 0;
        const imports = { ...wasi.wasiImport, random_get(address, length) {
          if (length !== 8) throw new Error("incorrect seed width");
          pointer = address;
          calls++;
          const errno = wasi.wasiImport.random_get(address, length);
          if (errno === 0) expected = new DataView(memory.buffer).getBigInt64(address, true);
          return errno;
        }};
        const { instance } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: imports });
        memory = instance.exports.memory;
        wasi.initialize(instance);
        for (let i = 0; i < 2; i++) {
          console.log(instance.exports.readSeed() === expected);
          console.log(new DataView(memory.buffer).getBigInt64(pointer, true) === 0n);
        }
        console.log(calls === 2);
        const { instance: unavailable } = await WebAssembly.instantiate(binary, {
          wasi_snapshot_preview1: { ...wasi.wasiImport, random_get() { return 1; } },
        });
        try { unavailable.exports.readSeed(); console.log("missed failure"); }
        catch (error) { console.log(error instanceof WebAssembly.RuntimeError); }
        """
        let run = try runUnderNode(wasm.bytes, script: runner)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "true\ntrue\ntrue\ntrue\ntrue\ntrue\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil
        )
        #expect(Set(js.stubbedCallees) == [bridge])
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("random_get"))
        let (helloModule, helloEntry) = makeHelloModule()
        let hello = try emit(helloModule, entry: helloEntry)
        #expect(!String(decoding: hello, as: UTF8.self).contains("random_get"))
    }

    @Test
    func wasiSystemTimingBridgesPreserveClockChoiceUnitsAndSaturation() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let bridges = [
            ("millis", "__kk_system_getTimeMillis"),
            ("currentMillis", "__kk_system_currentTimeMillis"),
            ("nanos", "__kk_system_getTimeNanos"),
            ("nanoTime", "__kk_system_nanoTime"),
            ("micros", "__kk_system_getTimeMicros"),
        ]
        let declarations = bridges.enumerated().map { index, bridge in
            let result = arena.appendExpr(.unit)
            let function = makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)), name: bridge.0, params: [],
                body: [
                    .call(callee: interner.intern(bridge.1), arguments: [], result: result, canThrow: false),
                    .returnValue(result),
                ]
            )
            return arena.appendDecl(.function(function))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        try #require(wasm.stubbedCallees.isEmpty)
        let script = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const binary = fs.readFileSync(process.argv[2]);
        const wasi = new WASI({ version: "preview1", args: [], env: {} });
        const expected = [
          [0, 1234567890123n], [0, 0xffffffffffffffffn],
          [1, 4567890n], [1, 0xffffffffffffffffn],
          [1, 9876543n], [1, 0xffffffffffffffffn],
        ];
        let index = 0;
        let memory;
        const imports = { ...wasi.wasiImport, clock_time_get(id, precision, out) {
          const pair = expected[index++];
          if (!pair || id !== pair[0] || precision !== 1n || out % 8 !== 0) {
            throw new Error("clock contract");
          }
          new DataView(memory.buffer).setBigUint64(out, pair[1], true);
          return 0;
        }};
        const { instance, module } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: imports });
        memory = instance.exports.memory;
        console.log(WebAssembly.Module.imports(module).filter(x => x.name === "clock_time_get").length);
        for (const name of ["millis", "currentMillis", "nanos", "nanoTime", "micros", "micros"]) {
          console.log(instance.exports[name]().toString());
        }
        console.log(index === expected.length);
        """
        let output = try runUnderNode(wasm.bytes, script: script)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "1\n1234567\n18446744073709\n4567890\n9223372036854775807\n9876\n9223372036854775\ntrue\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: DiagnosticEngine()
        )
        #expect(Set(js.stubbedCallees) == Set(bridges.map { $0.1 }))
    }

    @Test
    func wasiRealtimeReturnsAnInstantWithNormalizedEpochComponents() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        func exported(_ name: String, callee: String, receiver: Bool = false, more: [KIRExprID] = []) -> KIRDeclID {
            let symbol = SymbolID(rawValue: 100 + Int32(arena.declarations.count))
            let input = SymbolID(rawValue: 200 + symbol.rawValue)
            let params = receiver ? [KIRParameter(symbol: input, type: TypeID(rawValue: 0))] : []
            let result = arena.appendExpr(.unit)
            let args = (receiver ? [arena.appendExpr(.symbolRef(input))] : []) + more
            let body: [KIRInstruction] = [
                .call(callee: interner.intern(callee), arguments: args, result: result, canThrow: false),
                .returnValue(result),
            ]
            return arena.appendDecl(.function(makeFunction(symbol: symbol, name: name, params: params, body: body)))
        }
        let instant = WasmRuntimeHelpers.stableNominalTypeID("kotlin.time.Instant")
        let token = arena.appendExpr(.intLiteral(Int64(bitPattern: UInt64(instant) << 9 | 6)))
        let functions = [
            exported("systemNow", callee: "kk_clock_system_now"),
            exported("seconds", callee: "kk_instant_epoch_seconds", receiver: true),
            exported("nanos", callee: "kk_instant_nano_of_second", receiver: true),
            exported("isInstant", callee: "kk_op_is", receiver: true, more: [token]),
            exported("monotonic", callee: "__kk_time_mark_now_reading_nanos"),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: functions)], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let runner = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const binary = fs.readFileSync(process.argv[2]);
        const wasi = new WASI({ version: "preview1", args: [], env: {} });
        const { instance: live } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: wasi.wasiImport });
        wasi.initialize(live);
        const before = BigInt(Date.now()) - 60000n;
        const h = live.exports.systemNow();
        const now = live.exports.seconds(h) * 1000n + live.exports.nanos(h) / 1000000n;
        const after = BigInt(Date.now()) + 60000n;
        console.log(live.exports.isInstant(h) === 1n && now >= before && now <= after);
        console.log(live.exports.nanos(h) >= 0n && live.exports.nanos(h) < 1000000000n);
        const imports = WebAssembly.Module.imports(new WebAssembly.Module(binary));
        console.log(imports.filter(i => i.name === "clock_time_get").length === 1);

        let memory, current = 0n, failing = false;
        const ids = [];
        const { instance: fixed } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: {
          ...wasi.wasiImport, clock_time_get(id, precision, ptr) {
            if (precision !== 1n || ptr % 8 !== 0) throw new Error("clock contract");
            ids.push(id);
            if (failing) return 1;
            new DataView(memory.buffer).setBigUint64(ptr, current, true);
            return 0;
          },
        }});
        memory = fixed.exports.memory;
        for (const value of [0n, 999999999n, 1000000000n, 0xffffffffffffffffn]) {
          current = value;
          const instant = fixed.exports.systemNow();
          console.log(fixed.exports.seconds(instant) === value / 1000000000n &&
                      fixed.exports.nanos(instant) === value % 1000000000n);
        }
        console.log(fixed.exports.monotonic() === 0x7fffffffffffffffn);
        failing = true;
        try { fixed.exports.systemNow(); console.log("missed failure"); }
        catch (error) { console.log(error instanceof WebAssembly.RuntimeError); }
        console.log(ids.join(",") === "0,0,0,0,1,0");
        """
        let output = try runUnderNode(wasm.bytes, script: runner)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == String(repeating: "true\n", count: 10))

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil
        )
        #expect(Set(js.stubbedCallees) == ["kk_clock_system_now", "__kk_time_mark_now_reading_nanos"])
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("clock_time_get"))
    }

    @Test
    func wasiFileCloseConsumesTheGuestDescriptorAndThrowsTypedIOErrors() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let out = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: out,
                              canThrow: thrown != nil, thrownResult: thrown))
            return out
        }
        func report(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)])))
        }
        func close(_ fd: Int64) -> KIRExprID {
            let error = arena.appendExpr(.unit)
            _ = call("__kk_io_fs_close", [int(fd)], thrown: error)
            return error
        }
        func typeMatches(_ error: KIRExprID, _ name: String) {
            let id = WasmRuntimeHelpers.stableNominalTypeID(name)
            let token = int(Int64(bitPattern: UInt64(id) << 9 | 6))
            report(call("kk_op_is", [error, token]))
        }

        report(call("kk_op_eq", [close(3), int(0)]))
        let closed = close(3)
        typeMatches(closed, "kotlinx.io.IOException")
        typeMatches(closed, "java.io.IOException")
        typeMatches(closed, "kotlin.Exception")
        body.append(println(printlnRaw, call("__kk_throwable_message", [closed])))
        let negative = close(-1)
        typeMatches(negative, "kotlinx.io.IOException")
        body.append(println(printlnRaw, call("__kk_throwable_message", [negative])))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let script = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        import { fileURLToPath } from "node:url";
        const binary = fs.readFileSync(process.argv[2]);
        const scratch = fileURLToPath(new URL(".", import.meta.url));
        const wasi = new WASI({ version: "preview1", args: [], env: {}, preopens: { "/fixture": scratch } });
        const { instance } = await WebAssembly.instantiate(binary, { wasi_snapshot_preview1: wasi.wasiImport });
        wasi.start(instance);
        """
        let run = try runUnderNode(wasm.bytes, script: script)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "1\n1\n1\n1\nClose failed: Bad file descriptor\n1\nStream Closed\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmJS, diagnostics: nil
        )
        #expect(js.stubbedCallees.contains("__kk_io_fs_close"))
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("fd_close"))
        let (helloModule, helloEntry) = makeHelloModule()
        let hello = try emit(helloModule, entry: helloEntry)
        #expect(!String(decoding: hello, as: UTF8.self).contains("fd_close"))
    }

    @Test
    func wasiFileReadCopiesSignedBytesAtTheRequestedOffsetAndPreservesTypedErrors() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let out = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: out,
                              canThrow: thrown != nil, thrownResult: thrown))
            return out
        }
        func report(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)])))
        }
        func read(_ fd: Int64, _ array: KIRExprID, _ offset: Int64, _ count: Int64) -> (KIRExprID, KIRExprID) {
            let error = arena.appendExpr(.unit)
            return (call("__kk_io_fs_read", [int(fd), array, int(offset), int(count)], thrown: error), error)
        }
        func reportError(_ error: KIRExprID, _ name: String) {
            let id = WasmRuntimeHelpers.stableNominalTypeID(name)
            report(call("kk_op_is", [error, int(Int64(bitPattern: UInt64(id) << 9 | 6))]))
            body.append(println(printlnRaw, call("__kk_throwable_message", [error])))
        }
        let dst = call("kk_array_new", [int(6)])
        let bytes = call("kk_array_tag_type", [dst, int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.ByteArray"))])
        for index: Int64 in 0..<6 {
            _ = call("kk_array_set", [bytes, int(index), int(44)])
        }
        // The positive read reaches the last slot of the latest heap
        // allocation, before anything else is allocated.
        let (count, error) = read(0, bytes, 3, 3)
        report(count)
        report(error)
        for index: Int64 in 0..<6 {
            report(call("kk_array_get_inbounds", [bytes, int(index)]))
        }
        report(read(0, int(0), 999, 0).0)
        reportError(read(-1, bytes, 0, 0).1, "kotlinx.io.IOException")
        reportError(read(Int64(Int32.max) + 1, bytes, 0, 1).1, "kotlinx.io.IOException")
        reportError(read(0, int(Int64.min), 0, 1).1, "kotlin.IllegalArgumentException")
        reportError(read(0, bytes, 0, -1).1, "kotlin.IllegalArgumentException")
        reportError(read(0, bytes, 5, 2).1, "kotlin.IllegalArgumentException")
        reportError(read(30, bytes, 1, 1).1, "java.io.IOException")
        let (eof, eofError) = read(0, bytes, 0, 6)
        report(eof)
        report(eofError)
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let script = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const fixture = new URL("input.bin", import.meta.url);
        fs.writeFileSync(fixture, Buffer.from([0, 128, 255]));
        const stdin = fs.openSync(fixture, "r");
        try {
          const wasi = new WASI({ version: "preview1", args: [], env: {}, stdin });
          const calls = [];
          const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {
            wasi_snapshot_preview1: { ...wasi.wasiImport, fd_read(fd, iov, count, result) {
              calls.push(fd);
              if (calls.length === 1) return 27; // Interrupted before input was consumed.
              return wasi.wasiImport.fd_read(fd, iov, count, result);
            } },
          });
          wasi.start(instance);
          if (calls.join(",") !== "0,0,30,0") throw new Error("unexpected fd_read calls");
        } finally { fs.closeSync(stdin); }
        """
        let run = try runUnderNode(wasm.bytes, script: script)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == [
            "3", "0", "44", "44", "44", "0", "-128", "-1",
            "0", "1", "Stream Closed", "1", "Read failed: Bad file descriptor",
            "1", "Destination range [0, 1) is out of bounds.", "1", "byteCount (-1) < 0",
            "1", "Destination range [5, 7) is out of bounds.", "1", "Read failed: Bad file descriptor",
            "0", "0",
        ].joined(separator: "\n") + "\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmJS, diagnostics: nil
        )
        #expect(js.stubbedCallees.contains("__kk_io_fs_read"))
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("fd_read"))
        let (helloModule, helloEntry) = makeHelloModule()
        let hello = try emit(helloModule, entry: helloEntry)
        #expect(!String(decoding: hello, as: UTF8.self).contains("fd_read"))
    }

    @Test
    func wasiFileWriteDrainsShortWritesAndPreservesTypedErrors() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let stderr = interner.intern("$__kk_println_stderr")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let out = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: out,
                              canThrow: thrown != nil, thrownResult: thrown))
            return out
        }
        func report(_ value: KIRExprID) {
            body.append(println(stderr, call("kk_any_to_string", [value, int(1)])))
        }
        func write(_ fd: Int64, _ array: KIRExprID, _ offset: Int64, _ count: Int64) -> KIRExprID {
            let error = arena.appendExpr(.unit)
            _ = call("__kk_io_fs_write", [int(fd), array, int(offset), int(count)], thrown: error)
            return error
        }
        func reportError(_ error: KIRExprID, _ name: String) {
            let type = WasmRuntimeHelpers.stableNominalTypeID(name)
            report(call("kk_op_is", [error, int(Int64(bitPattern: UInt64(type) << 9 | 6))]))
            body.append(println(stderr, call("__kk_throwable_message", [error])))
        }

        let array = call("kk_array_new", [int(6)])
        let bytes = call("kk_array_tag_type", [array, int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.ByteArray"))])
        for (i, value) in [Int64(44), 0, -128, -1, 127, 44].enumerated() {
            _ = call("kk_array_set", [bytes, int(Int64(i)), int(value)])
        }
        report(write(1, int(0), 999, 0))
        report(write(1, bytes, 1, 4))
        report(call("kk_array_get_inbounds", [bytes, int(2)]))
        reportError(write(1, bytes, 6, 1), "kotlin.IllegalArgumentException")
        reportError(write(1, bytes, 0, -1), "kotlin.IllegalArgumentException")
        reportError(write(-1, bytes, 0, 1), "kotlinx.io.IOException")
        reportError(write(Int64(Int32.max) + 1, bytes, 0, 1), "kotlinx.io.IOException")
        reportError(write(30, bytes, 1, 1), "java.io.IOException")
        reportError(write(1, bytes, 1, 1), "kotlinx.io.IOException")
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let script = """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const data = new URL("guest-data.bin", import.meta.url);
        const reports = new URL("guest-reports.txt", import.meta.url);
        const stdout = fs.openSync(data, "w");
        const stderr = fs.openSync(reports, "w");
        try {
          const wasi = new WASI({ version: "preview1", args: [], env: {}, stdout, stderr });
          const sizes = [];
          const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {
            wasi_snapshot_preview1: { ...wasi.wasiImport, fd_write(fd, iov, count, result) {
              if (fd !== 1) return wasi.wasiImport.fd_write(fd, iov, count, result);
              const memory = new DataView(instance.exports.memory.buffer);
              const length = memory.getUint32(iov + 4, true);
              sizes.push(length);
              if (sizes.length === 1) return 27; // Interrupted before any output.
              if (sizes.length === 4) return 0; // Successful host status, but no progress.
              if (sizes.length === 2) memory.setUint32(iov + 4, 2, true);
              return wasi.wasiImport.fd_write(fd, iov, count, result);
            } },
          });
          wasi.start(instance);
          if (sizes.join(",") !== "4,4,2,1") throw new Error("unexpected fd_write chunk sequence");
        } finally { fs.closeSync(stdout); fs.closeSync(stderr); }
        console.log(fs.readFileSync(data).toString("hex"));
        process.stdout.write(fs.readFileSync(reports));
        """
        let run = try runUnderNode(wasm.bytes, script: script)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == [
            "0080ff7f", "0", "0", "-128", "1", "Source range [6, 7) is out of bounds.",
            "1", "byteCount (-1) < 0", "1", "Stream Closed", "1", "Write failed: Bad file descriptor",
            "1", "Write failed: Bad file descriptor", "1", "Write failed: Input/output error",
        ].joined(separator: "\n") + "\n")

        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmJS, diagnostics: nil
        )
        #expect(js.stubbedCallees.contains("__kk_io_fs_write"))
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("wasi_snapshot_preview1"))
    }

    @Test
    func runsSourceUppercaseHelperUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let input = arena.appendExpr(.unit)
        let uppercase = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: input, value: .stringLiteral(interner.intern("aZé𐐨ß"))),
            .call(callee: interner.intern("kk_string_uppercase"), arguments: [input], result: uppercase, canThrow: false),
            println(interner.intern("__kk_println_raw"), uppercase),
            .returnUnit,
        ]
        let declID = arena.appendDecl(.function(makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "AZé𐐨ß\n")
    }

    @Test
    func characterCodeHelperHasOneArgument() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_char_code"))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_char_code", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_char_code", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_char_code", argumentCount: 2))
    }

    @Test
    func characterDigitValueHandlesUnicodeDecimalsAndActualCharCodeUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let tag = arena.appendExpr(.intLiteral(14))
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [value, tag])))
        }
        for codeUnit: UInt32 in [0x30, 0x39, 0x41, 0x7A, 0x663, 0x96F, 0xFF19, 0xFF3A, 0xFF41, 0xD800, 0xDFFF] {
            let char = arena.appendExpr(.charLiteral(codeUnit))
            printInt(call("__kk_char_digit_value", [call("kk_char_code", [char])]))
        }
        for scalar: Int64 in [-1, 0xB2, 0x2163, 0x1D7D7, 0x1D7D8, 0x110000] {
            printInt(call("__kk_char_digit_value", [arena.appendExpr(.intLiteral(scalar))]))
        }
        // Raw bridge sentinels differ from public Char identity fallback;
        // retain explicit coverage of supplementary and invalid raw inputs.
        for scalar: Int64 in [0x61, 0xC9, 0xE9, 0x130, 0xDF, 0x1C6, 0x1F80, 0xD800, 0x10428, 0x110000, -1] {
            let code = arena.appendExpr(.intLiteral(scalar))
            for helper in ["__kk_char_uppercase_code", "__kk_char_lowercase_code", "__kk_char_titlecase_code",
                           "__kk_wasm_char_upper", "__kk_wasm_char_lower", "__kk_wasm_char_title"] {
                printInt(call(helper, [code]))
            }
        }
        body.append(.returnUnit)
        let declaration = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_char_digit_value"))
        #expect(!names.contains("$stub_kk_char_code"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        let expected = [
            "0\n9\n10\n35\n3\n9\n9\n35\n10\n-1\n-1\n-1\n-1\n-1\n9\n0\n-1\n",
            "65\n97\n65\n65\n97\n65\n",
            "201\n233\n201\n201\n233\n201\n",
            "201\n233\n201\n201\n233\n201\n",
            "304\n105\n304\n304\n105\n304\n",
            "-1\n223\n-1\n223\n223\n223\n",
            "452\n454\n453\n452\n454\n453\n",
            "8072\n8064\n8072\n8072\n8064\n8072\n",
            "-1\n-1\n-1\n55296\n55296\n55296\n",
            "66560\n66600\n66560\n66600\n66600\n66600\n",
            "-1\n-1\n-1\n1114112\n1114112\n1114112\n",
            "-1\n-1\n-1\n-1\n-1\n-1\n"
        ].joined()
        #expect(result.stdout == expected)
    }

    func emit(_ module: KIRModule, entry: SymbolID) throws -> [UInt8] {
        let diagnostics = DiagnosticEngine()
        let result = try WasmEmitter().emitModule(
            module: module,
            interner: interner,
            symbols: nil,
            types: nil,
            entrySymbol: entry,
            target: .wasmWASI,
            diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        return result.bytes
    }

    func runUnderNode(_ bytes: [UInt8], script: String? = nil) throws -> (stdout: String, stderr: String, status: Int32)? {
        guard let node = nodePath() else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wasm-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wasmPath = dir.appendingPathComponent("test.wasm").path
        let runnerPath = dir.appendingPathComponent("run.mjs").path
        try Data(bytes).write(to: URL(fileURLWithPath: wasmPath))
        let runner = script ?? """
        import { WASI } from "node:wasi";
        import fs from "node:fs";
        const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
        const { instance } = await WebAssembly.instantiate(
          fs.readFileSync(process.argv[2]),
          { wasi_snapshot_preview1: wasi.wasiImport }
        );
        process.exit(wasi.start(instance) ?? 0);
        """
        try runner.write(toFile: runnerPath, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: node)
        process.arguments = [runnerPath, wasmPath]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let stdout = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let stderr = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (stdout, stderr, process.terminationStatus)
    }

    func makeFunction(
        symbol: SymbolID,
        name: String,
        params: [KIRParameter],
        body: [KIRInstruction]
    ) -> KIRFunction {
        KIRFunction(
            symbol: symbol,
            name: interner.intern(name),
            params: params,
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false
        )
    }

    func println(_ callee: InternedString, _ arg: KIRExprID) -> KIRInstruction {
        .call(
            symbol: nil,
            callee: callee,
            arguments: [arg],
            result: nil,
            canThrow: false,
            thrownResult: nil
        )
    }

    @Test
    func runsObjectFieldsAndIsCheckUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let words = e(), typeID = e(), obj = e(), slot = e(), value = e()
        let field = e(), s1 = e(), child = e(), parent = e()
        let token = e(), isResult = e(), s2 = e()
        let nominalToken = Int64(200) << 9 | 6
        let body: [KIRInstruction] = [
            .constValue(result: words, value: .intLiteral(3)),
            .constValue(result: typeID, value: .intLiteral(100)),
            .call(symbol: nil, callee: interner.intern("kk_object_new"),
                  arguments: [words, typeID], result: obj,
                  canThrow: false, thrownResult: nil),
            .constValue(result: slot, value: .intLiteral(2)),
            .constValue(result: value, value: .intLiteral(42)),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [obj, slot, value], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_get_inbounds"),
                  arguments: [obj, slot], result: field,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [field], result: s1,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s1),
            .constValue(result: child, value: .intLiteral(100)),
            .constValue(result: parent, value: .intLiteral(200)),
            .call(symbol: nil, callee: interner.intern("__kk_type_register_super"),
                  arguments: [child, parent], result: nil,
                  canThrow: false, thrownResult: nil),
            .constValue(result: token, value: .intLiteral(nominalToken)),
            .call(symbol: nil, callee: interner.intern("kk_op_is"),
                  arguments: [obj, token], result: isResult,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [isResult], result: s2,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s2),
            .returnUnit,
        ]
        let function = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout.contains("42") == true)
        #expect(run?.stdout.contains("1") == true)
    }

    @Test
    func checksBoxedEnumNominalTypesUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func value(_ kind: KIRExprKind) -> KIRExprID {
            let id = arena.appendExpr(kind)
            body.append(.constValue(result: id, value: kind))
            return id
        }
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments,
                              result: result, canThrow: false))
            return result
        }

        let ordinal = value(.intLiteral(1))
        let entryName = value(.stringLiteral(interner.intern("ONE")))
        let declaredClass = value(.intLiteral(100))
        let ancestor = value(.intLiteral(200))
        _ = call("__kk_type_register_super", [declaredClass, ancestor])
        let boxed = call("kk_enum_box_ordinal", [ordinal, entryName, declaredClass])
        let null = value(.null)
        let cases: [(KIRExprID, Int64)] = [
            (boxed, 100 << 9 | 6),
            (boxed, 200 << 9 | 6),
            (boxed, 300 << 9 | 6),
            (ordinal, 100 << 9 | 6),
            (null, 100 << 9 | 6),
            (null, 100 << 9 | 0x100 | 6),
        ]
        for (input, token) in cases {
            let answer = call("kk_op_is", [input, value(.intLiteral(token))])
            let rendered = call("kk_any_to_string", [answer])
            body.append(println(interner.intern("__kk_println_raw"), rendered))
        }
        body.append(.returnUnit)
        let declID = arena.appendDecl(.function(makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let result = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(result.status == 0)
        #expect(result.stdout == "1\n1\n0\n0\n0\n1\n")
    }

    @Test
    func preservesInvocationWhenTaggingAFunctionReferenceUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let entrySymbol = SymbolID(rawValue: 2)
        var body: [KIRInstruction] = []
        func value(_ kind: KIRExprKind) -> KIRExprID {
            let id = arena.appendExpr(kind)
            body.append(.constValue(result: id, value: kind))
            return id
        }
        func call(_ name: String, _ arguments: [KIRExprID], canThrow: Bool = false) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments,
                              result: result, canThrow: canThrow))
            return result
        }

        let entry = value(.symbolRef(entrySymbol))
        let zero = value(.intLiteral(0))
        let closure = call("kk_function_create_0", [entry, zero])
        let tagged = call("kk_callable_ref_tag_kfunction", [
            closure, value(.stringLiteral(interner.intern("entry"))),
            value(.stringLiteral(interner.intern("String"))), zero, zero,
        ])
        body.append(.jumpIfEqual(lhs: closure, rhs: tagged, target: 70))
        let changed = value(.stringLiteral(interner.intern("changed handle")))
        body.append(println(interner.intern("__kk_println_raw"), changed))
        body.append(.returnUnit)
        body.append(.label(70))
        let returned = call("kk_function_invoke_0", [tagged], canThrow: true)
        body.append(println(interner.intern("__kk_println_raw"), returned))
        body.append(.returnUnit)
        let main = arena.appendDecl(.function(makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)))
        let greeting = arena.appendExpr(.unit)
        let target = arena.appendDecl(.function(makeFunction(
            symbol: entrySymbol, name: "entry",
            params: [KIRParameter(symbol: SymbolID(rawValue: 3), type: TypeID(rawValue: 0))],
            body: [
                .constValue(result: greeting, value: .stringLiteral(interner.intern("hello"))),
                .returnValue(greeting),
            ]
        )))
        let module = KIRModule(files: [
            KIRFile(fileID: FileID(rawValue: 0), decls: [main, target]),
        ], arena: arena)
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(run.status == 0)
        #expect(run.stdout == "hello\n")
    }

    @Test
    func handlesNullableEnumItableRegistrationFromKotlinSource() throws {
        let source = """
        enum class Entry { ZERO, ONE }
        fun none(): Entry? = null
        fun typed(): Entry = Entry.ONE

        fun main(): Int {
            var observed = 0
            if (none() === null) observed += 1
            if (typed().ordinal == 1) observed += 2
            return observed
        }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("wasm-enum-singletons-\(UUID().uuidString)").path
            let wasmPath = output + ".wasm"
            defer { try? FileManager.default.removeItem(atPath: wasmPath) }
            let options = CompilerOptions(
                moduleName: "WasmEnumSingletons", inputs: [input], outputPath: output,
                emit: .executable, target: .wasmWASI, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToLowering(context)
            try CodegenPhase().run(context)
            try #require(!context.diagnostics.hasError)
            let wasm = try Data(contentsOf: URL(fileURLWithPath: wasmPath))
            let script = """
            import { WASI } from "node:wasi";
            import fs from "node:fs";
            const wasi = new WASI({ version: "preview1", args: [], env: {}, returnOnExit: true });
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
              { wasi_snapshot_preview1: wasi.wasiImport });
            console.log(instance.exports.main().toString());
            """
            if let run = try runUnderNode(Array(wasm), script: script) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
                #expect(run.stdout == "3\n")
            }
        }
    }

    @Test
    func runsVirtualDispatchUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let targetSymbol = SymbolID(rawValue: 2)
        let paramSymbol = SymbolID(rawValue: 3)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let seven = e(.intLiteral(7))
        let target = makeFunction(
            symbol: targetSymbol,
            name: "target",
            params: [KIRParameter(symbol: paramSymbol, type: TypeID(rawValue: 0))],
            body: [.constValue(result: seven, value: .intLiteral(7)), .returnValue(seven)]
        )
        let words = e(), typeID = e(), obj = e(), slot = e(), fref = e()
        let r = e(), s = e()
        let body: [KIRInstruction] = [
            .constValue(result: words, value: .intLiteral(3)),
            .constValue(result: typeID, value: .intLiteral(100)),
            .call(symbol: nil, callee: interner.intern("kk_object_new"),
                  arguments: [words, typeID], result: obj,
                  canThrow: false, thrownResult: nil),
            .constValue(result: slot, value: .intLiteral(0)),
            .constValue(result: fref, value: .symbolRef(targetSymbol)),
            .call(symbol: nil, callee: interner.intern("__kk_object_register_vtable_method"),
                  arguments: [obj, slot, fref], result: nil,
                  canThrow: false, thrownResult: nil),
            .virtualCall(symbol: nil, callee: interner.intern("target"),
                         receiver: obj, arguments: [], result: r,
                         canThrow: false, thrownResult: nil, dispatch: .vtable(slot: 0)),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [r], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .returnUnit,
        ]
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let d1 = arena.appendDecl(.function(main))
        let d2 = arena.appendDecl(.function(target))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [d1, d2])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout.contains("7") == true)
    }

    @Test
    func runsThrowCatchUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let boomSymbol = SymbolID(rawValue: 2)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let msg = e(), exc = e()
        let boom = makeFunction(
            symbol: boomSymbol,
            name: "boom",
            params: [],
            body: [
                .constValue(result: msg, value: .stringLiteral(interner.intern("x"))),
                .call(symbol: nil, callee: interner.intern("__kk_exception_new_message"),
                      arguments: [msg], result: exc,
                      canThrow: false, thrownResult: nil),
                .rethrow(value: exc),
            ]
        )
        let ret = e(), slot = e(), sMiss = e(), sCaught = e(), sAfter = e()
        let catchLabel: Int32 = 50, doneLabel: Int32 = 51
        let body: [KIRInstruction] = [
            .call(symbol: nil, callee: interner.intern("boom"),
                  arguments: [], result: ret,
                  canThrow: true, thrownResult: slot),
            .jumpIfNotNull(value: slot, target: catchLabel),
            .constValue(result: sMiss, value: .stringLiteral(interner.intern("miss"))),
            println(interner.intern("__kk_println_raw"), sMiss),
            .jump(doneLabel),
            .label(catchLabel),
            .constValue(result: sCaught, value: .stringLiteral(interner.intern("caught"))),
            println(interner.intern("__kk_println_raw"), sCaught),
            .label(doneLabel),
            .constValue(result: sAfter, value: .stringLiteral(interner.intern("after"))),
            println(interner.intern("__kk_println_raw"), sAfter),
            .returnUnit,
        ]
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let d1 = arena.appendDecl(.function(main))
        let d2 = arena.appendDecl(.function(boom))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [d1, d2])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout.contains("caught") == true)
        #expect(run?.stdout.contains("after") == true)
    }

    @Test
    func localClassCastUsesRegisteredNamesAndARealException() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func string(_ value: String) -> KIRExprID { arena.appendExpr(.stringLiteral(interner.intern(value))) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let out = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: out,
                              canThrow: thrown != nil, thrownResult: thrown))
            return out
        }
        func report(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)])))
        }
        func token(_ type: Int64, nullable: Bool = false) -> KIRExprID {
            int(Int64(bitPattern: UInt64(type) << 9 | (nullable ? 0x106 : 6)))
        }
        let plainID = WasmRuntimeHelpers.stableNominalTypeID("sample.Plain")
        let localID = WasmRuntimeHelpers.stableNominalTypeID("sample.__localdecl_Hidden")
        _ = call("__kk_kclass_register_metadata", [
            token(plainID), string("sample.Plain"), string("Plain"), int(0),
            int(0), int(0), int(0), int(1),
        ])
        // A token record may also cache an enum entries list. Its storage
        // must not alias the cast-name slot, even if both share one token.
        let values = call("kk_array_new", [int(1)])
        let cached = call("__kk_enum_make_entries_list_cached", [values, int(1), token(localID)])
        report(call("__kk_list_size", [cached]))
        // The registration may be emitted with the nullable target token.
        // It must be found both by that target and by a non-null source.
        _ = call("__kk_kclass_register_cast_name", [token(localID, nullable: true), string("sample.cast$Hidden")])
        let cachedAgain = call("__kk_enum_make_entries_list_cached", [values, int(1), token(localID)])
        report(call("__kk_list_size", [cachedAgain]))
        report(call("kk_op_eq", [cached, cachedAgain]))
        let plain = call("kk_object_new", [int(2), int(plainID)])
        let local = call("kk_object_new", [int(2), int(localID)])
        let exceptionID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.ClassCastException")
        for (source, target) in [(plain, token(localID, nullable: true)), (local, token(plainID))] {
            let error = arena.appendExpr(.unit)
            _ = call("kk_op_cast", [source, target], thrown: error)
            report(call("kk_op_is", [error, token(exceptionID)]))
            body.append(println(printlnRaw, call("__kk_throwable_message", [error])))
        }
        // Preserve the generic typed cast and null failures introduced on
        // master before this more specific naming path.
        let unknownID = WasmRuntimeHelpers.stableNominalTypeID("sample.Unknown")
        let nullExceptionID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.NullPointerException")
        for (source, target, failureID) in [
            (plain, token(unknownID), exceptionID),
            (int(0), token(localID), exceptionID),
            (int(Int64.min), token(localID), nullExceptionID),
        ] {
            let error = arena.appendExpr(.unit)
            _ = call("kk_op_cast", [source, target], thrown: error)
            report(call("kk_op_is", [error, token(failureID)]))
            body.append(println(printlnRaw, call("__kk_throwable_message", [error])))
        }
        let noError = arena.appendExpr(.unit)
        let good = call("kk_op_cast", [local, token(localID)], thrown: noError)
        report(call("kk_op_eq", [good, local]))
        report(noError)
        let missing = call("kk_op_safe_cast", [plain, token(localID)])
        report(call("kk_op_eq", [missing, int(Int64.min)]))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let run = try runUnderNode(wasm.bytes)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "1", "1", "1",
            "1", "class sample.Plain cannot be cast to class sample.cast$Hidden",
            "1", "class sample.cast$Hidden cannot be cast to class sample.Plain",
            "1", "value cannot be cast to the requested type",
            "1", "value cannot be cast to the requested type",
            "1", "null cannot be cast to a non-null type",
            "1", "0", "1",
        ].joined(separator: "\n") + "\n")

        let invalidArena = KIRArena()
        let wrong = makeFunction(symbol: main, name: "main", params: [], body: [
            .call(callee: interner.intern("__kk_kclass_register_cast_name"),
                  arguments: [invalidArena.appendExpr(.intLiteral(0))], result: nil, canThrow: false),
            .returnUnit,
        ])
        let invalid = invalidArena.appendDecl(.function(wrong))
        let invalidModule = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [invalid])], arena: invalidArena
        )
        let invalidWasm = try WasmEmitter().emitModule(
            module: invalidModule, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        #expect(invalidWasm.stubbedCallees == ["__kk_kclass_register_cast_name"])
    }

    @Test
    func reversedRangesPreserveNominalProgressionFamilyAndUnsignedIteration() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let families = ["int","long","char","uint","ulong"]
        let rangeNames = ["__kk_op_rangeTo","__kk_long_rangeTo","__kk_char_rangeTo","__kk_uint_rangeTo","__kk_ulong_rangeTo"]
        for (kind,family) in families.enumerated() {
            for progression in [false,true] {
                let arity=progression ? 3:2
                let params=(0..<arity).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
                let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
                var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
                let range=call(progression ? "__kk_"+family+"_progression_fromClosedRange":rangeNames[kind],args,&body)
                let reversed=call("__kk_range_reversed",[range],&body)
                body.append(.returnValue(reversed))
                function(Int32(kind*2+(progression ? 2:1)),"reverse"+String(kind*2+(progression ? 1:0)),params,body)
            }
        }
        for (idx,name) in ["__kk_range_first","__kk_range_last","__kk_range_step","kk_object_type_id","kk_iterable_iterator","kk_iterator_hasNext","kk_iterator_next"].enumerated() {
            let p=KIRParameter(symbol:SymbolID(rawValue:100),type:type), arg=arena.appendExpr(.symbolRef(p.symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(p.symbol))]
            let result=call(name,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+20),"query"+String(idx),[p],body)
        }
        let params=(0..<2).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
        let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
        var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
        let result=call("kk_op_is",args,&body)
        body.append(.returnValue(result));function(30,"isType",params,body)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const cases = [[0, "1", "4", "1", "4", "1", "-1", "IntProgression", []], [0, "4", "1", "1", "1", "4", "-1", "IntProgression", []], [1, "1", "5", "2", "5", "1", "-2", "IntProgression", []], [1, "5", "1", "-2", "1", "5", "2", "IntProgression", []], [1, "5", "1", "2", "1", "5", "-2", "IntProgression", []], [2, "1", "4", "1", "4", "1", "-1", "LongProgression", []], [2, "4", "1", "1", "1", "4", "-1", "LongProgression", []], [3, "1", "5", "2", "5", "1", "-2", "LongProgression", []], [3, "5", "1", "-2", "1", "5", "2", "LongProgression", []], [3, "5", "1", "2", "1", "5", "-2", "LongProgression", []], [4, "1", "4", "1", "4", "1", "-1", "CharProgression", []], [4, "4", "1", "1", "1", "4", "-1", "CharProgression", []], [5, "1", "5", "2", "5", "1", "-2", "CharProgression", []], [5, "5", "1", "-2", "1", "5", "2", "CharProgression", []], [5, "5", "1", "2", "1", "5", "-2", "CharProgression", []], [6, "1", "4", "1", "4", "1", "-1", "UIntProgression", ["4", "3", "2", "1"]], [6, "4", "1", "1", "1", "4", "-1", "UIntProgression", []], [6, "4294967292", "4294967294", "1", "4294967294", "4294967292", "-1", "UIntProgression", ["4294967294", "4294967293", "4294967292"]], [7, "1", "5", "2", "5", "1", "-2", "UIntProgression", ["5", "3", "1"]], [7, "5", "1", "-2", "1", "5", "2", "UIntProgression", ["1", "3", "5"]], [7, "5", "1", "2", "1", "5", "-2", "UIntProgression", []], [7, "4294967292", "4294967294", "2", "4294967294", "4294967292", "-2", "UIntProgression", ["4294967294", "4294967292"]], [8, "1", "4", "1", "4", "1", "-1", "ULongProgression", ["4", "3", "2", "1"]], [8, "4", "1", "1", "1", "4", "-1", "ULongProgression", []], [8, "-4", "-2", "1", "-2", "-4", "-1", "ULongProgression", ["-2", "-3", "-4"]], [9, "1", "5", "2", "5", "1", "-2", "ULongProgression", ["5", "3", "1"]], [9, "5", "1", "-2", "1", "5", "2", "ULongProgression", ["1", "3", "5"]], [9, "5", "1", "2", "1", "5", "-2", "ULongProgression", []], [9, "-4", "-2", "2", "-2", "-4", "-2", "ULongProgression", ["-2", "-4"]]];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function nominal(name) {
            let h=14695981039346656037n;
            for(const c of new TextEncoder().encode("kotlin.ranges."+name))h=BigInt.asUintN(64,(h^BigInt(c))*1099511628211n);
            return (h & ((1n<<55n)-1n)) || 1n;
        }
        let fieldFailures=0, typeFailures=0, iterableFailures=0, iterableCount=0;
        for (const [kind,f,l,s,first,last,step,name,wanted] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const args=[BigInt(f),BigInt(l)];
            if(kind%2)args.push(BigInt(s));
            const obj=e["reverse"+kind](...args);
            const fields=[e.query0(obj),e.query1(obj),e.query2(obj)].map(String);
            if(fields.join("|")!==[first,last,step].join("|")){++fieldFailures;console.log("field",kind,args.map(String),fields,[first,last,step]);}
            const tag=nominal(name), type=e.query3(obj);
            // Test the real nominal is helper as well as the exact allocated tag.
            const wrong=name==="IntProgression"?"LongProgression":"IntProgression";
            const yes=e.isType(obj,(tag<<9n)|6n), no=e.isType(obj,(nominal(wrong)<<9n)|6n);
            if(type!==tag||yes!==1n||no!==0n){++typeFailures;console.log("type",kind,name,String(type),String(yes),String(no));}
            if(kind>=6) {
                ++iterableCount; const got=[];
                try {
                    const it=e.query4(obj);
                    for(let n=0;n<16&&e.query5(it)!==0n;n++)got.push(String(e.query6(it)));
                    if(got.join(",")!==wanted.join(",")){++iterableFailures;console.log("iter",kind,got,wanted);}
                } catch(err){++iterableFailures;console.log("iter",kind,String(err));}
            }
        }
        console.log(cases.length+" cases, fields "+fieldFailures+", nominal "+typeFailures+", iterable "+iterableFailures+"/"+iterableCount);
        assert.deepEqual([fieldFailures,typeFailures,iterableFailures],[0,0,0]);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "29 cases, fields 0, nominal 0, iterable 0/14\n")
    }

    @Test
    func runsArrayIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let count = e(), arr = e(), idx = e(), value = e(), packed = e()
        let elem = e(), s1 = e(), size = e(), s2 = e()
        var body: [KIRInstruction] = [
            .constValue(result: count, value: .intLiteral(3)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [count], result: arr,
                  canThrow: false, thrownResult: nil),
            .constValue(result: idx, value: .intLiteral(1)),
            .constValue(result: value, value: .intLiteral(8)),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [arr, idx, value], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_of"),
                  arguments: [arr, count], result: packed,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_get"),
                  arguments: [packed, idx], result: elem,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [elem], result: s1,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s1),
            .call(symbol: nil, callee: interner.intern("__kk_array_size"),
                  arguments: [packed], result: size,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [size], result: s2,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s2),
        ]
        // Direct array/list helper ABI: raw asList must observe backing
        // storage writes while toList retains its earlier element.
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = e()
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: result,
                              canThrow: false, thrownResult: nil))
            return result
        }
        let snapshot = call("__kk_intArray_toList", [packed])
        let view = call("__kk_intArray_asList", [packed])
        let nine = e(), negativeOne = e()
        body.append(.constValue(result: nine, value: .intLiteral(9)))
        _ = call("kk_array_set", [packed, idx, nine])
        func printElement(_ list: KIRExprID) {
            let word = call("__kk_list_get", [list, idx])
            let text = call("kk_any_to_string", [word])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        printElement(snapshot)
        printElement(view)
        // Converted aliases must both apply the existing unsigned mask.
        body.append(.constValue(result: negativeOne, value: .intLiteral(-1)))
        _ = call("kk_array_set", [packed, idx, negativeOne])
        printElement(call("__kk_uByteArray_toList", [packed]))
        printElement(call("__kk_uByteArray_asList", [packed]))
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "8\n3\n8\n9\n255\n255\n")
    }

    @Test
    func signedProgressionStepReportsRejectedValue() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func stableTypeID(_ fqName: String) -> Int64 {
            let hash = StableFNV1a64.digest(fqName)
            let payload = Int64(bitPattern: hash) & ((Int64(1) << 55) - 1)
            return payload == 0 ? 1 : payload
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
                  thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let methods=["__kk_op_step","__kk_op_step","__kk_char_range_step","__kk_uint_step","__kk_ulong_step"]
        let creators=["__kk_op_rangeTo","__kk_long_rangeTo","__kk_char_rangeTo","__kk_uint_rangeTo","__kk_ulong_rangeTo"]
        let params=(0..<3).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
        for idx in methods.indices {
            let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            let range=call(creators[idx],Array(args.prefix(2)),&body)
            body.append(.storeGlobal(value:int(0),symbol:lastError))
            let thrown=arena.appendExpr(.unit)
            // Inspect the Wasm raw helper exception even for the
            // unsigned ABI controls; source-level require is separate.
            let result=call(methods[idx],[range,args[2]],&body,thrown:thrown)
            body.append(.storeGlobal(value:thrown,symbol:lastError))
            body.append(.returnValue(result));function(Int32(idx+1),"step"+String(idx),params,body)
        }
        let error=arena.appendExpr(.unit)
        function(20,"lastError",[],[.loadGlobal(result:error,symbol:lastError),.returnValue(error)])
        function(21,"argumentErrorType",[],[.returnValue(int(stableTypeID("kotlin.IllegalArgumentException")))])
        for (idx,name) in ["__kk_range_first","__kk_range_last","__kk_range_step","__kk_throwable_message","kk_object_type_id"].enumerated() {
            let p=params[0], arg=arena.appendExpr(.symbolRef(p.symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(p.symbol))]
            let result=call(name,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+22),"query"+String(idx),[p],body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const cases = [[0, "1", "9", "0", ["IllegalArgumentException", "Step must be positive, was: 0."]], [0, "1", "9", "-1", ["IllegalArgumentException", "Step must be positive, was: -1."]], [0, "1", "9", "-17", ["IllegalArgumentException", "Step must be positive, was: -17."]], [0, "1", "9", "-2147483648", ["IllegalArgumentException", "Step must be positive, was: -2147483648."]], [0, "1", "9", "1", ["1", "9", "1"]], [0, "1", "9", "2", ["1", "9", "2"]], [0, "1", "9", "3", ["1", "7", "3"]], [1, "1", "9", "0", ["IllegalArgumentException", "Step must be positive, was: 0."]], [1, "1", "9", "-1", ["IllegalArgumentException", "Step must be positive, was: -1."]], [1, "1", "9", "-17", ["IllegalArgumentException", "Step must be positive, was: -17."]], [1, "1", "9", "-2147483648", ["IllegalArgumentException", "Step must be positive, was: -2147483648."]], [1, "1", "9", "1", ["1", "9", "1"]], [1, "1", "9", "2", ["1", "9", "2"]], [1, "1", "9", "3", ["1", "7", "3"]], [1, "1", "9", "-9223372036854775808", ["IllegalArgumentException", "Step must be positive, was: -9223372036854775808."]], [1, "1", "9", "-9223372036854775807", ["IllegalArgumentException", "Step must be positive, was: -9223372036854775807."]], [1, "1", "9", "-4294967313", ["IllegalArgumentException", "Step must be positive, was: -4294967313."]], [2, "1", "9", "0", ["IllegalArgumentException", "Step must be positive, was: 0."]], [2, "1", "9", "-1", ["IllegalArgumentException", "Step must be positive, was: -1."]], [2, "1", "9", "-17", ["IllegalArgumentException", "Step must be positive, was: -17."]], [2, "1", "9", "-2147483648", ["IllegalArgumentException", "Step must be positive, was: -2147483648."]], [2, "1", "9", "1", ["1", "9", "1"]], [2, "1", "9", "2", ["1", "9", "2"]], [2, "1", "9", "3", ["1", "7", "3"]], [3, "1", "9", "0", ["IllegalArgumentException", "Step must be positive, was: 0."]], [3, "1", "9", "-1", ["IllegalArgumentException", "Step must be positive, was: -1."]], [3, "1", "9", "-17", ["IllegalArgumentException", "Step must be positive, was: -17."]], [3, "1", "9", "-2147483648", ["IllegalArgumentException", "Step must be positive, was: -2147483648."]], [3, "1", "9", "1", ["1", "9", "1"]], [3, "1", "9", "2", ["1", "9", "2"]], [3, "1", "9", "3", ["1", "7", "3"]], [4, "1", "9", "0", ["IllegalArgumentException", "Step must be positive, was: 0."]], [4, "1", "9", "-1", ["IllegalArgumentException", "Step must be positive, was: -1."]], [4, "1", "9", "-17", ["IllegalArgumentException", "Step must be positive, was: -17."]], [4, "1", "9", "-2147483648", ["IllegalArgumentException", "Step must be positive, was: -2147483648."]], [4, "1", "9", "1", ["1", "9", "1"]], [4, "1", "9", "2", ["1", "9", "2"]], [4, "1", "9", "3", ["1", "7", "3"]], [4, "1", "9", "-9223372036854775808", ["IllegalArgumentException", "Step must be positive, was: -9223372036854775808."]], [4, "1", "9", "-9223372036854775807", ["IllegalArgumentException", "Step must be positive, was: -9223372036854775807."]], [4, "1", "9", "-4294967313", ["IllegalArgumentException", "Step must be positive, was: -4294967313."]]];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function read(e,p) {
            const v=new DataView(e.memory.buffer), ptr=Number(p);
            const data=Number(v.getBigInt64(ptr,true)), len=Number(v.getBigInt64(ptr+16,true));
            return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,data,len));
        }
        let failures=0, mismatchedType=0, positives=0;
        for(const [kind,f,l,s,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const result=e["step"+kind](BigInt(f),BigInt(l),BigInt(s));
            const err=e.lastError();
            let actual;
            if(expected[0]==="IllegalArgumentException") {
                if(err===0n){actual=["NO ERROR"];}
                else {
                    const type=e.query4(err);
                    if(type!==e.argumentErrorType())++mismatchedType;
                    actual=[type===e.argumentErrorType()?"IllegalArgumentException":"WRONG TYPE",read(e,e.query3(err))];
                }
            } else {
                ++positives;
                actual=err!==0n?["UNEXPECTED ERROR"]:[e.query0(result),e.query1(result),e.query2(result)].map(String);
            }
            if(actual.join("|")!==expected.join("|")) {++failures;console.log(kind,s,actual,expected);}
        }
        console.log(cases.length+" cases, "+failures+" mismatches, "+mismatchedType+" wrong types, "+positives+" valid controls");
        assert.deepEqual([failures,mismatchedType],[0,0]);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "41 cases, 0 mismatches, 0 wrong types, 15 valid controls\n")
    }

    @Test
    func exitProcessUsesWASIHostExitAndNeverReturns() throws {
        let name = "__kk_system_exitProcess"
        #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))

        func module(status: Int64, includeMarkers: Bool) -> (KIRModule, SymbolID) {
            let arena = KIRArena(), main = SymbolID(rawValue: 1)
            let before = arena.appendExpr(.unit)
            let value = arena.appendExpr(.unit)
            let after = arena.appendExpr(.unit)
            var body: [KIRInstruction] = []
            if includeMarkers {
                body.append(.constValue(result: before, value: .intLiteral(11)))
                body.append(.call(callee: interner.intern("__kk_wasm_println_int"), arguments: [before], result: nil, canThrow: false))
            }
            body.append(.constValue(result: value, value: .intLiteral(status)))
            body.append(.call(callee: interner.intern(name), arguments: [value], result: nil, canThrow: false))
            // Direct KIR deliberately leaves a post-call marker. Nothing's
            // host exit must make it unreachable, even if the caller has not
            // separately terminated its block.
            if includeMarkers {
                body.append(.constValue(result: after, value: .intLiteral(99)))
                body.append(.call(callee: interner.intern("__kk_wasm_println_int"), arguments: [after], result: nil, canThrow: false))
            }
            body.append(.returnUnit)
            let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
            return (KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena), main)
        }

        for status: Int64 in [0, 23, 255, 256, -1, Int64(Int32.min), Int64(Int32.max)] {
            let (kir, entry) = module(status: status, includeMarkers: true)
            let diagnostics = DiagnosticEngine()
            let emission = try WasmEmitter().emitModule(module: kir, interner: interner, symbols: nil, types: nil,
                entrySymbol: entry, target: .wasmWASI, diagnostics: diagnostics)
            #expect(!diagnostics.hasError)
            #expect(emission.stubbedCallees.isEmpty)
            if let run = try runUnderNode(emission.bytes) {
                #expect(run.status == Int32(truncatingIfNeeded: status) & 0xff, Comment(rawValue: run.stderr))
                #expect(run.stdout == "11\n")
            }

            if status == 23, let run = try runUnderNode(emission.bytes, script: """
            import assert from "node:assert/strict";
            import fs from "node:fs";
            let exits = 0;
            const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {
              wasi_snapshot_preview1: {
                fd_write: () => 0,
                proc_exit: status => { assert.equal(status, 23); exits++; }
              }
            });
            assert.throws(() => instance.exports._start(), WebAssembly.RuntimeError);
            assert.equal(exits, 1);
            console.log("trapped");
            """) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
                #expect(run.stdout == "trapped\n")
            }
        }

        // A JS module has no proc_exit host contract. It must remain an
        // explicitly reported unsupported callee, not acquire a fake WASI import.
        let (kir, entry) = module(status: 23, includeMarkers: false)
        let diagnostics = DiagnosticEngine()
        let js = try WasmEmitter().emitModule(module: kir, interner: interner, symbols: nil, types: nil,
            entrySymbol: entry, target: .wasmJS, diagnostics: diagnostics)
        #expect(js.stubbedCallees == [name])
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-WASM-0001" })
        #expect(!String(decoding: js.bytes, as: UTF8.self).contains("proc_exit"))
    }

    @Test
    func reportsUncaughtExceptionOnStderrUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let msg = e(), exc = e()
        let main = makeFunction(
            symbol: mainSymbol,
            name: "main",
            params: [],
            body: [
                .constValue(result: msg, value: .stringLiteral(interner.intern("kaboom"))),
                .call(symbol: nil, callee: interner.intern("__kk_exception_new_message"),
                      arguments: [msg], result: exc,
                      canThrow: false, thrownResult: nil),
                .rethrow(value: exc),
            ]
        )
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 70)
        #expect(run?.stderr.contains("Uncaught Kotlin exception: java.lang.Exception: kaboom") == true)
    }

    @Test
    func signedRangeUntilMinimumIsCanonicalEmpty() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let params = (0..<2).map {KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
        for (idx,name) in ["__kk_op_rangeUntil","__kk_long_rangeUntil","__kk_char_rangeUntil"].enumerated() {
            let args=params.map {arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map {.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            let result=call(name,args,&body)
            body.append(.returnValue(result));function(Int32(idx+1),"until"+String(idx),params,body)
        }
        for (idx,name) in ["__kk_range_first","__kk_range_last","__kk_range_step","__kk_range_isEmpty"].enumerated() {
            let p=params[0], arg=arena.appendExpr(.symbolRef(p.symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(p.symbol))]
            let result=call(name,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+4),"query"+String(idx),[p],body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        // Official Kotlin 2.4.20 until and rangeUntil: first, last, step, isEmpty.
        const cases = [
            [0, "-2147483648", "-2147483648", "1", "0", "1", 1],
            [0, "-2147483647", "-2147483648", "1", "0", "1", 1],
            [0, "2147483647", "-2147483648", "1", "0", "1", 1],
            [0, "-2147483648", "-2147483647", "-2147483648", "-2147483648", "1", 0],
            [0, "-2147483647", "-2147483647", "-2147483647", "-2147483648", "1", 1],
            [0, "-2147483648", "-2147483646", "-2147483648", "-2147483647", "1", 0],
            [0, "5", "10", "5", "9", "1", 0],
            [0, "10", "5", "10", "4", "1", 1],
            [0, "2147483647", "2147483647", "2147483647", "2147483646", "1", 1],
            [0, "2147483646", "2147483647", "2147483646", "2147483646", "1", 0],
            [1, "-9223372036854775808", "-9223372036854775808", "1", "0", "1", 1],
            [1, "-9223372036854775807", "-9223372036854775808", "1", "0", "1", 1],
            [1, "9223372036854775807", "-9223372036854775808", "1", "0", "1", 1],
            [1, "-9223372036854775808", "-9223372036854775807", "-9223372036854775808", "-9223372036854775808", "1", 0],
            [1, "-9223372036854775807", "-9223372036854775807", "-9223372036854775807", "-9223372036854775808", "1", 1],
            [1, "-9223372036854775808", "-9223372036854775806", "-9223372036854775808", "-9223372036854775807", "1", 0],
            [1, "5", "10", "5", "9", "1", 0],
            [1, "10", "5", "10", "4", "1", 1],
            [1, "9223372036854775807", "9223372036854775807", "9223372036854775807", "9223372036854775806", "1", 1],
            [1, "9223372036854775806", "9223372036854775807", "9223372036854775806", "9223372036854775806", "1", 0],
            [2, "0", "0", "1", "0", "1", 1],
            [2, "1", "0", "1", "0", "1", 1],
            [2, "65535", "0", "1", "0", "1", 1],
            [2, "0", "1", "0", "0", "1", 0],
            [2, "1", "1", "1", "0", "1", 1],
            [2, "0", "2", "0", "1", "1", 0],
            [2, "5", "10", "5", "9", "1", 0],
            [2, "10", "5", "10", "4", "1", 1],
            [2, "65535", "65535", "65535", "65534", "1", 1],
            [2, "65534", "65535", "65534", "65534", "1", 0]
        ];
        for (const [kind,f,l,...expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const obj=e["until"+kind](BigInt(f),BigInt(l));
            const actual=expected.map((_,i)=>String(e["query"+i](obj)));
            assert.deepEqual(actual,expected.map(String));
        }
        console.log(cases.length+" signed rangeUntil cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "30 signed rangeUntil cases\n")
    }

    @Test
    func runsListIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let zero = e(), one = e(), two = e(), three = e(), packed = e()
        let list = e(), addOk = e(), size = e(), s1 = e(), idx = e(), elem = e(), s2 = e()
        let iter = e(), hasNext = e(), falseE = e(), next = e(), s3 = e()
        let loop: Int32 = 60, done: Int32 = 61
        let taken = e(), dropped = e(), copied = e(), aliasCopy = e()
        var body: [KIRInstruction] = [
            .constValue(result: two, value: .intLiteral(2)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [two], result: packed,
                  canThrow: false, thrownResult: nil),
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [packed, zero, one], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [packed, one, two], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_array_list_of"),
                  arguments: [packed, two], result: list,
                  canThrow: false, thrownResult: nil),
            .constValue(result: three, value: .intLiteral(3)),
            .call(symbol: nil, callee: interner.intern("__kk_mutable_list_add"),
                  arguments: [list, three], result: addOk,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_list_size"),
                  arguments: [list], result: size,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [size], result: s1,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s1),
            .constValue(result: idx, value: .intLiteral(1)),
            .call(symbol: nil, callee: interner.intern("__kk_list_get"),
                  arguments: [list, idx], result: elem,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [elem], result: s2,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s2),
            .call(symbol: nil, callee: interner.intern("kk_list_iterator"),
                  arguments: [list], result: iter,
                  canThrow: false, thrownResult: nil),
            .label(loop),
            .call(symbol: nil, callee: interner.intern("kk_list_iterator_hasNext"),
                  arguments: [iter], result: hasNext,
                  canThrow: false, thrownResult: nil),
            .constValue(result: falseE, value: .boolLiteral(false)),
            .jumpIfEqual(lhs: hasNext, rhs: falseE, target: done),
            .call(symbol: nil, callee: interner.intern("kk_list_iterator_next"),
                  arguments: [iter], result: next,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [next], result: s3,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s3),
            .jump(loop),
            .label(done),
        ]
        // Exercise both runtime mode families and the existing source alias
        // through the same KIR/Node invocation, preserving their result ABI.
        for (name, arguments, result) in [
            ("__kk_wasm_iterable_take", [list, two], taken),
            ("__kk_wasm_iterable_drop", [list, one], dropped),
            ("__kk_wasm_iterable_to_mutable_list", [list], copied),
            ("toMutableList", [list], aliasCopy),
        ] {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: arguments, result: result,
                              canThrow: false, thrownResult: nil))
        }
        for (name, arguments) in [
            ("__kk_list_size", [taken]),
            ("__kk_list_get", [taken, zero]),
            ("__kk_list_size", [dropped]),
            ("__kk_list_get", [dropped, zero]),
            ("__kk_wasm_iterable_first", [list]),
            ("__kk_wasm_iterable_last", [list]),
            ("__kk_list_size", [aliasCopy]),
            ("kk_structural_eq", [copied, aliasCopy]),
        ] {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: arguments, result: elem,
                              canThrow: false, thrownResult: nil))
            body.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                              arguments: [elem, one], result: s2,
                              canThrow: false, thrownResult: nil))
            body.append(println(interner.intern("__kk_println_raw"), s2))
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "3\n2\n1\n2\n3\n2\n1\n2\n2\n1\n3\n3\n1\n")
    }

    @Test
    func signedWideProgressionMembershipUsesUnsignedDistance() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let parameters = (0..<4).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
        let args = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var body: [KIRInstruction] = zip(args, parameters).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let range = call("__kk_long_progression_fromClosedRange", Array(args.prefix(3)), &body)
        let result = call("__kk_range_contains", [range,args[3]], &body)
        body.append(.returnValue(result))
        function(1, "contains", parameters, body)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        // Official Kotlin 2.4.20 sparse LongProgression membership.
        const cases = [
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "-9223372036854775808", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "-9223372036854775807", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "-1", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "0", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "1", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "9223372036854775806", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775807", "9223372036854775807", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "9223372036854775807", 1],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "9223372036854775806", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "0", 1],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "-1", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "-2", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "-9223372036854775807", 1],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", "-9223372036854775808", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "-9223372036854775808", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "-2", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "-1", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "0", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "2", 0],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "9223372036854775804", 1],
            ["-9223372036854775808", "9223372036854775807", "9223372036854775806", "9223372036854775807", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "9223372036854775807", 1],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "1", 1],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "0", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "-1", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "-3", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "-9223372036854775804", 0],
            ["9223372036854775807", "-9223372036854775808", "-9223372036854775806", "-9223372036854775808", 0],
            ["-9223372036854775808", "9223372036854775807", "4611686018427387904", "-9223372036854775808", 1],
            ["-9223372036854775808", "9223372036854775807", "4611686018427387904", "-4611686018427387904", 1],
            ["-9223372036854775808", "9223372036854775807", "4611686018427387904", "0", 1],
            ["-9223372036854775808", "9223372036854775807", "4611686018427387904", "4611686018427387904", 1],
            ["-9223372036854775808", "9223372036854775807", "4611686018427387904", "9223372036854775807", 0],
            ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", "9223372036854775807", 1],
            ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", "4611686018427387903", 1],
            ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", "-1", 1],
            ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", "-4611686018427387905", 1],
            ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", "-9223372036854775808", 0],
            ["1", "9", "2", "0", 0],
            ["1", "9", "2", "1", 1],
            ["1", "9", "2", "2", 0],
            ["1", "9", "2", "9", 1],
            ["1", "9", "2", "10", 0],
            ["9", "1", "-2", "0", 0],
            ["9", "1", "-2", "1", 1],
            ["9", "1", "-2", "2", 0],
            ["9", "1", "-2", "9", 1],
            ["9", "1", "-2", "10", 0],
            ["2", "1", "1", "1", 0],
            ["2", "1", "1", "2", 0],
            ["1", "2", "-1", "1", 0],
            ["1", "2", "-1", "2", 0]
        ];
        for (const [f,l,s,v,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            assert.equal(e.contains(BigInt(f),BigInt(l),BigInt(s),BigInt(v)), BigInt(expected));
        }
        console.log(cases.length+" signed range memberships");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "52 signed range memberships\n")
    }

    @Test
    func runsMapSetIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let zero = e(), one = e(), two = e(), three = e(), seven = e(), nine = e()
        let keys = e(), vals = e(), map = e(), size = e(), got = e(), s = e()
        let setElems = e(), set = e(), ok = e(), setSize = e(), c1 = e(), c2 = e()
        let iter = e(), hasNext = e(), falseE = e(), entry = e()
        let entK = e(), entV = e(), sk = e(), sv = e(), ss = e(), sc = e()
        let loop: Int32 = 60, done: Int32 = 61
        var body: [KIRInstruction] = [
            .constValue(result: one, value: .intLiteral(1)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [one], result: keys,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [one], result: vals,
                  canThrow: false, thrownResult: nil),
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: seven, value: .intLiteral(7)),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [keys, zero, one], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [vals, zero, seven], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_linked_hash_map_of"),
                  arguments: [keys, vals, one], result: map,
                  canThrow: false, thrownResult: nil),
            .constValue(result: two, value: .intLiteral(2)),
            .constValue(result: nine, value: .intLiteral(9)),
            .call(symbol: nil, callee: interner.intern("__kk_mutable_map_put"),
                  arguments: [map, two, nine], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_map_size"),
                  arguments: [map], result: size,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [size], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_map_get"),
                  arguments: [map, two], result: got,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [got], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_mutable_map_iterator"),
                  arguments: [map], result: iter,
                  canThrow: false, thrownResult: nil),
            .label(loop),
            .call(symbol: nil, callee: interner.intern("kk_iterator_hasNext"),
                  arguments: [iter], result: hasNext,
                  canThrow: false, thrownResult: nil),
            .constValue(result: falseE, value: .boolLiteral(false)),
            .jumpIfEqual(lhs: hasNext, rhs: falseE, target: done),
            .call(symbol: nil, callee: interner.intern("kk_iterator_next"),
                  arguments: [iter], result: entry,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_pair_first"),
                  arguments: [entry], result: entK,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_pair_second"),
                  arguments: [entry], result: entV,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [entK], result: sk,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), sk),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [entV], result: sv,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), sv),
            .jump(loop),
            .label(done),
            .constValue(result: three, value: .intLiteral(3)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [three], result: setElems,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [setElems, zero, one], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [setElems, one, two], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [setElems, two, two], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_linked_hash_set_of"),
                  arguments: [setElems, three], result: set,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_mutable_set_add"),
                  arguments: [set, three], result: ok,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_set_size"),
                  arguments: [set], result: setSize,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [setSize], result: ss,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), ss),
            .call(symbol: nil, callee: interner.intern("__kk_set_contains"),
                  arguments: [set, two], result: c1,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [c1], result: sc,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), sc),
            .call(symbol: nil, callee: interner.intern("__kk_set_contains"),
                  arguments: [set, nine], result: c2,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [c2], result: sc,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), sc),
        ]
        func literal(_ value: Int64) -> KIRExprID { e(.intLiteral(value)) }
        func call(_ callee: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = e()
            body.append(.call(callee: interner.intern(callee), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func singletonMap(_ key: KIRExprID, _ value: KIRExprID) -> KIRExprID {
            let keys = call("kk_array_new", [one])
            let values = call("kk_array_new", [one])
            _ = call("kk_array_set", [keys, zero, key])
            _ = call("kk_array_set", [values, zero, value])
            return call("__kk_hash_map_of", [keys, values, one])
        }
        let throwingElement = call("__kk_illegal_state_exception_new", [])
        let nilValue = literal(Int64.min)
        let nullLeft = singletonMap(one, nilValue)
        let nullRight = singletonMap(throwingElement, nilValue)
        let valueLeft = singletonMap(one, throwingElement)
        let valueRight = singletonMap(one, seven)
        _ = call("kk_object_register_equals_override", [
            throwingElement, e(.symbolRef(throwingEquals)),
        ])
        for (lhs, rhs) in [(nullLeft, nullRight), (valueLeft, valueRight)] {
            let thrown = e()
            let result = call("kk_structural_eq", [lhs, rhs], thrown: thrown)
            let identity = call("kk_op_eq", [thrown, throwingElement])
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [identity, one])))
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [result, one])))
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argument = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let throwingDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingMapElementEquals", params: [receiver, argument],
            body: [
                println(interner.intern("__kk_println_raw"), e(.stringLiteral(interner.intern("map element equals")))),
                .rethrow(value: e(.symbolRef(receiver.symbol))),
            ]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID, throwingDecl])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "2\n9\n1\n7\n2\n9\n3\n1\n0\nmap element equals\n1\n0\nmap element equals\n1\n0\n")
    }

    @Test
    func signedRangeMaterializationStopsBeforeTerminalWrap() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let parameters = (0..<3).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
        for (index, name) in ["__kk_range_sum", "__kk_range_to_list"].enumerated() {
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(arguments, parameters).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let range = call("__kk_long_progression_fromClosedRange", arguments, &body)
            let result = call(name, [range], &body)
            body.append(.returnValue(result))
            function(Int32(index + 1), index == 0 ? "sum" : "list", parameters, body)
        }
        for (index, name) in ["__kk_list_size", "__kk_list_get"].enumerated() {
            let params = Array(parameters.prefix(index + 1))
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = call(name, args, &body)
            body.append(.returnValue(result))
            function(Int32(index + 3), index == 0 ? "size" : "get", params, body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        // Official Kotlin 2.4.20 LongProgression sum and toList observations.
        const cases = [["1","3","1","6",["1","2","3"]],["3","1","-1","6",["3","2","1"]],["1","5","2","9",["1","3","5"]],["2","5","2","6",["2","4"]],["2","1","1","0",[]],["1","2","-1","0",[]],["9223372036854775807","9223372036854775807","1","9223372036854775807",["9223372036854775807"]],["9223372036854775805","9223372036854775807","1","9223372036854775802",["9223372036854775805","9223372036854775806","9223372036854775807"]],["9223372036854775803","9223372036854775807","2","9223372036854775799",["9223372036854775803","9223372036854775805","9223372036854775807"]],["9223372036854775804","9223372036854775807","2","-6",["9223372036854775804","9223372036854775806"]],["-9223372036854775808","-9223372036854775808","-1","-9223372036854775808",["-9223372036854775808"]],["-9223372036854775806","-9223372036854775808","-1","-9223372036854775805",["-9223372036854775806","-9223372036854775807","-9223372036854775808"]],["-9223372036854775804","-9223372036854775808","-2","-9223372036854775802",["-9223372036854775804","-9223372036854775806","-9223372036854775808"]],["-9223372036854775805","-9223372036854775808","-2","4",["-9223372036854775805","-9223372036854775807"]],["-9223372036854775808","-9223372036854775808","1","-9223372036854775808",["-9223372036854775808"]],["9223372036854775807","9223372036854775807","-1","9223372036854775807",["9223372036854775807"]],["9223372036854775806","9223372036854775806","9223372036854775807","9223372036854775806",["9223372036854775806"]],["-9223372036854775807","-9223372036854775807","-9223372036854775807","-9223372036854775807",["-9223372036854775807"]]];
        // Wide-distance normalized ABI controls: the mathematical count is three in each direction.
        cases.push(["-9223372036854775808","9223372036854775806","9223372036854775807","-3",["-9223372036854775808","-1","9223372036854775806"]],["9223372036854775807","-9223372036854775807","-9223372036854775807","0",["9223372036854775807","0","-9223372036854775807"]]);
        for (const [f,l,s,expectedSum,expectedItems] of cases) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e.sum(BigInt(f),BigInt(l),BigInt(s)),BigInt(expectedSum));
            const result=e.list(BigInt(f),BigInt(l),BigInt(s));
            assert.equal(e.size(result),BigInt(expectedItems.length));
            for(let i=0;i<expectedItems.length;++i)
                assert.equal(e.get(result,BigInt(i)),BigInt(expectedItems[i]));
        }
        console.log(cases.length*2+" signed range cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "40 signed range cases\n")
    }

    @Test
    func rangeMaterializationRejectsImpossibleCardinalityBeforeAllocation() throws {
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
            symbols: nil, types: nil, isWASI: false, target: .wasmJS
        )
        // Test-only allocator probe. It fails immediately even if an old
        // unguarded emitter tries to materialize a huge range; no allocation
        // or traversal can follow this import.
        let probe = context.module.addImportFunction(
            module: "probe", name: "array",
            type: WasmFuncType(params: [.i64], results: [.i64])
        )
        context.helperIndexByName["kk_array_new/1"] = probe
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        context.assertionsEnabledGlobal = context.module.addGlobal(initialValue: 0, name: "assertions")
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.edgeHeadGlobal = context.module.addGlobal(initialValue: 0, name: "edges")
        context.typeEdgeEpochGlobal = context.module.addGlobal(initialValue: 0, name: "edgeEpoch")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 32, name: "dataEnd")
        context.forceCheckedShutdownGlobal = context.module.addGlobal(initialValue: 0, name: "shutdown")
        let index = context.emittedHelperIndex(for: "__kk_range_to_list", argumentCount: 1)
        context.module.addExport(name: "list", kind: .function, index: index)
        context.module.exportMemoryName = "memory"
        context.module.memoryMinPages = 1
        #expect(context.unresolvedCallees.isEmpty)
        try #require(context.dataCursor <= 65536)
        let script = """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const min = -(1n << 63n), max = (1n << 63n) - 1n;
        const limit = ((1n << 32n) - 16n) / 8n;
        const stop = new Error("test allocator probe");
        const invalid = [[min,max,1n],[max,min,-1n],[0n,limit,1n],[limit,0n,-1n]];
        const valid = [
            [0n,limit-1n,1n,limit],[limit-1n,0n,-1n,limit],
            [min,max-1n,max,3n],[max,min+1n,-max,3n],
            [1n,3n,1n,3n],[3n,1n,-1n,3n],
            [2n,1n,1n,0n],[1n,2n,-1n,0n],[0n,0n,0n,0n]
        ];
        function fresh(f,l,s) {
            const calls = [];
            const e = new WebAssembly.Instance(module, {probe:{array(count) {
                calls.push(count);
                throw stop;
            }}}).exports;
            const p = e.memory.buffer.byteLength - 64;
            const view = new DataView(e.memory.buffer);
            view.setBigInt64(p+16,f,true);
            view.setBigInt64(p+24,l,true);
            view.setBigInt64(p+32,s,true);
            const before = new Uint8Array(e.memory.buffer).slice();
            return {e, p:BigInt(p), calls, before};
        }
        for (const [f,l,s] of invalid) {
            const {e,p,calls,before} = fresh(f,l,s);
            assert.throws(() => e.list(p), WebAssembly.RuntimeError);
            assert.deepEqual(calls, []);
            assert.deepEqual(new Uint8Array(e.memory.buffer), before);
        }
        for (const [f,l,s,count] of valid) {
            const {e,p,calls,before} = fresh(f,l,s);
            assert.throws(() => e.list(p), error => error === stop);
            assert.deepEqual(calls, [count]);
            assert.deepEqual(new Uint8Array(e.memory.buffer), before);
        }
        console.log("range cardinality preflight");
        """
        if let run = try runUnderNode(context.module.encode(), script: script) {
            #expect(run.status == 0, Comment(rawValue: run.stderr))
            #expect(run.stdout == "range cardinality preflight\n")
        }
    }

    @Test
    func runsRangeIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let zero = e(), one = e(), two = e(), three = e(), four = e(), five = e()
        let charA = e(), charC = e(), tagChar = e()
        let range1 = e(), range2 = e(), range3 = e(), range4 = e(), stepped = e()
        let iter = e(), hasNext = e(), falseE = e(), v = e(), s = e()
        let first = e(), last = e(), list = e(), size = e(), sum = e(), le = e()
        let loop1: Int32 = 70, done1: Int32 = 71
        let loop2: Int32 = 72, done2: Int32 = 73
        let loop3: Int32 = 74, done3: Int32 = 75
        let loop4: Int32 = 76, done4: Int32 = 77
        func rangeLoop(_ rangeExpr: KIRExprID, loop: Int32, done: Int32,
                       taggedChar: Bool = false) -> [KIRInstruction] {
            var ins: [KIRInstruction] = [
                .call(symbol: nil, callee: interner.intern("__kk_range_for_in_iterator"),
                      arguments: [rangeExpr], result: iter,
                      canThrow: false, thrownResult: nil),
                .label(loop),
                .call(symbol: nil, callee: interner.intern("__kk_range_for_in_hasNext"),
                      arguments: [iter], result: hasNext,
                      canThrow: false, thrownResult: nil),
                .constValue(result: falseE, value: .boolLiteral(false)),
                .jumpIfEqual(lhs: hasNext, rhs: falseE, target: done),
                .call(symbol: nil, callee: interner.intern("__kk_range_for_in_next"),
                      arguments: [iter], result: v,
                      canThrow: false, thrownResult: nil),
            ]
            if taggedChar {
                ins.append(contentsOf: [
                    .constValue(result: tagChar, value: .intLiteral(4)),
                    .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                          arguments: [v, tagChar], result: s,
                          canThrow: false, thrownResult: nil),
                ])
            } else {
                ins.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                                 arguments: [v], result: s,
                                 canThrow: false, thrownResult: nil))
            }
            ins.append(contentsOf: [
                println(interner.intern("__kk_println_raw"), s),
                .jump(loop),
                .label(done),
            ])
            return ins
        }
        var body: [KIRInstruction] = [
            .constValue(result: one, value: .intLiteral(1)),
            .constValue(result: five, value: .intLiteral(5)),
            .call(symbol: nil, callee: interner.intern("__kk_op_rangeTo"),
                  arguments: [one, five], result: range1,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_range_first"),
                  arguments: [range1], result: first,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [first], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_range_last"),
                  arguments: [range1], result: last,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [last], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
        ]
        body.append(contentsOf: rangeLoop(range1, loop: loop1, done: done1))
        body.append(contentsOf: [
            .constValue(result: two, value: .intLiteral(2)),
            .call(symbol: nil, callee: interner.intern("__kk_op_downTo"),
                  arguments: [five, one], result: range2,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_op_step"),
                  arguments: [range2, two], result: stepped,
                  canThrow: false, thrownResult: nil),
        ])
        body.append(contentsOf: rangeLoop(stepped, loop: loop2, done: done2))
        body.append(contentsOf: [
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: three, value: .intLiteral(3)),
            .call(symbol: nil, callee: interner.intern("__kk_op_rangeUntil"),
                  arguments: [zero, three], result: range3,
                  canThrow: false, thrownResult: nil),
        ])
        body.append(contentsOf: rangeLoop(range3, loop: loop3, done: done3))
        body.append(contentsOf: [
            .constValue(result: charA, value: .charLiteral(97)),
            .constValue(result: charC, value: .charLiteral(99)),
            .call(symbol: nil, callee: interner.intern("__kk_char_rangeTo"),
                  arguments: [charA, charC], result: range4,
                  canThrow: false, thrownResult: nil),
        ])
        body.append(contentsOf: rangeLoop(range4, loop: loop4, done: done4, taggedChar: true))
        body.append(contentsOf: [
            .constValue(result: four, value: .intLiteral(4)),
            .call(symbol: nil, callee: interner.intern("__kk_op_rangeTo"),
                  arguments: [one, four], result: range1,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_range_to_list"),
                  arguments: [range1], result: list,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_list_size"),
                  arguments: [list], result: size,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [size], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_int_range_induction_add"),
                  arguments: [three, two], result: sum,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [sum], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_int_range_induction_le"),
                  arguments: [three, five], result: le,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [le], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .returnUnit,
        ])
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "1\n5\n1\n2\n3\n4\n5\n5\n3\n1\n0\n1\n2\na\nb\nc\n4\n5\n1\n")
    }

    @Test
    func signedRangeCountUsesUnsignedDistance() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let parameters = (0..<3).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
        let args = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var body: [KIRInstruction] = zip(args, parameters).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let range = call("__kk_long_progression_fromClosedRange", args, &body)
        let result = call("__kk_range_count", [range], &body)
        body.append(.returnValue(result))
        function(1, "count", parameters, body)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        // Official Kotlin 2.4.20 LongProgression.count(), all counts representable as Int.
        const cases = [["1", "3", "1", 3], ["3", "1", "-1", 3], ["1", "5", "2", 3], ["2", "5", "2", 2], ["2", "1", "1", 0], ["1", "2", "-1", 0], ["-9223372036854775808", "9223372036854775807", "9223372036854775807", 3], ["9223372036854775807", "-9223372036854775808", "-9223372036854775807", 3], ["-9223372036854775808", "0", "9223372036854775807", 2], ["0", "-9223372036854775808", "-9223372036854775807", 2], ["-9223372036854775808", "9223372036854775807", "4611686018427387904", 4], ["9223372036854775807", "-9223372036854775808", "-4611686018427387904", 4], ["-9223372036854775808", "-9223372036854775808", "1", 1], ["9223372036854775807", "9223372036854775807", "-1", 1], ["-9223372036854775807", "9223372036854775807", "9223372036854775807", 3], ["9223372036854775807", "-9223372036854775807", "-9223372036854775807", 3]];
        for (const [f,l,s,expected] of cases) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e.count(BigInt(f),BigInt(l),BigInt(s)), BigInt(expected));
        }
        console.log(cases.length+" signed range counts");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "16 signed range counts\n")
    }

    @Test
    func runsCollectionHOFIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        let throwingLookupEquals = SymbolID(rawValue: 3)
        let matchingLookupEquals = SymbolID(rawValue: 4)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let zero = e(), one = e(), two = e(), three = e(), seven = e(), eight = e()
        let arr = e(), list = e(), idx = e(), s = e()
        let sep = e(), prefix = e(), postfix = e(), mask = e(), joined = e()
        let strA = e(), strB = e(), strHi = e(), tag1 = e()
        let setArr = e(), set = e()
        var body: [KIRInstruction] = [
            .constValue(result: three, value: .intLiteral(3)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [three], result: arr,
                  canThrow: false, thrownResult: nil),
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
            .constValue(result: two, value: .intLiteral(2)),
            .constValue(result: seven, value: .intLiteral(7)),
            .constValue(result: eight, value: .intLiteral(8)),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [arr, zero, seven], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [arr, one, eight], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [arr, two, eight], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_list_of"),
                  arguments: [arr, three], result: list,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_list_index_of"),
                  arguments: [list, eight], result: idx,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [idx], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .call(symbol: nil, callee: interner.intern("__kk_list_last_index_of"),
                  arguments: [list, eight], result: idx,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [idx], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .virtualCall(symbol: nil, callee: interner.intern("indexOf"),
                         receiver: list, arguments: [eight], result: idx,
                         canThrow: false, thrownResult: nil,
                         dispatch: .itableDynamic(
                            interfaceTypeID: WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.List"), methodSlot: 6)),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [idx], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .virtualCall(symbol: nil, callee: interner.intern("lastIndexOf"),
                         receiver: list, arguments: [eight], result: idx,
                         canThrow: false, thrownResult: nil,
                         dispatch: .itableDynamic(
                            interfaceTypeID: WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.List"), methodSlot: 7)),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [idx], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
            .constValue(result: sep, value: .stringLiteral(interner.intern("-"))),
            .constValue(result: prefix, value: .stringLiteral(interner.intern("["))),
            .constValue(result: postfix, value: .stringLiteral(interner.intern("]"))),
            .call(symbol: nil, callee: interner.intern("__kk_string_joinToString"),
                  arguments: [list, sep, prefix, postfix], result: joined,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), joined),
            // The symbol-less `$default` forwarder routes by name; the real
            // calling convention is (recv, sep, prefix, postfix, limit,
            // truncated, transform, mask) — mask=63 defaults every param,
            // so zero args pick the Kotlin defaults.
            .constValue(result: mask, value: .intLiteral(63)),
            .call(symbol: nil, callee: interner.intern("joinToString$default"),
                  arguments: [list, zero, zero, zero, zero, zero, zero, mask], result: joined,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), joined),
            .constValue(result: two, value: .intLiteral(2)),
            .call(symbol: nil, callee: interner.intern("kk_array_new"),
                  arguments: [two], result: setArr,
                  canThrow: false, thrownResult: nil),
            .constValue(result: strA, value: .stringLiteral(interner.intern("a"))),
            .constValue(result: strB, value: .stringLiteral(interner.intern("b"))),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [setArr, zero, strA], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_array_set"),
                  arguments: [setArr, one, strB], result: nil,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("__kk_set_of"),
                  arguments: [setArr, two], result: set,
                  canThrow: false, thrownResult: nil),
            .constValue(result: sep, value: .stringLiteral(interner.intern("+"))),
            .call(symbol: nil, callee: interner.intern("__kk_string_joinToString"),
                  arguments: [set, sep, zero, zero], result: joined,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), joined),
            .constValue(result: strHi, value: .stringLiteral(interner.intern("hi"))),
            .constValue(result: tag1, value: .intLiteral(1)),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [strHi, tag1], result: s,
                  canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), s),
        ]
        func call(_ name: String, _ arguments: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = e()
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        let first = call("__kk_illegal_state_exception_new", [])
        let last = call("__kk_illegal_state_exception_new", [])
        let throwingElements = call("kk_array_new", [three])
        _ = call("kk_array_set", [throwingElements, zero, first])
        _ = call("kk_array_set", [throwingElements, one, seven])
        _ = call("kk_array_set", [throwingElements, two, last])
        let throwingList = call("__kk_list_of", [throwingElements, three])
        for element in [first, last] {
            _ = call("kk_object_register_equals_override", [element, e(.symbolRef(throwingEquals))])
        }
        let throwingKey = call("__kk_illegal_state_exception_new", [])
        let matchingKey = call("__kk_illegal_state_exception_new", [])
        _ = call("kk_object_register_equals_override", [throwingKey, e(.symbolRef(throwingLookupEquals))])
        _ = call("kk_object_register_equals_override", [matchingKey, e(.symbolRef(matchingLookupEquals))])
        for (name, expectedException) in [
            ("__kk_list_index_of", first), ("__kk_list_last_index_of", last), ("__kk_list_lastIndexOf", last),
        ] {
            // Stored-element overrides are not called when looking up an Int.
            let storedThrown = e()
            let storedResult = call(name, [throwingList, seven], thrown: storedThrown)
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [storedThrown, one])))
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [storedResult, one])))
            let thrown = e()
            let result = call(name, [throwingList, throwingKey], thrown: thrown)
            let identity = call("kk_op_eq", [thrown, expectedException])
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [identity, one])))
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [result, one])))
            let matching = call(name, [throwingList, matchingKey])
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [matching, one])))
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argument = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let throwingDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingListElementEquals", params: [receiver, argument],
            body: [
                println(interner.intern("__kk_println_raw"), e(.stringLiteral(interner.intern("list element equals")))),
                .rethrow(value: e(.symbolRef(receiver.symbol))),
            ]
        )))
        let lookupDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingLookupEquals, name: "throwingListLookupEquals", params: [receiver, argument],
            body: [
                println(interner.intern("__kk_println_raw"), e(.stringLiteral(interner.intern("list lookup equals")))),
                .rethrow(value: e(.symbolRef(argument.symbol))),
            ]
        )))
        let matchingDecl = arena.appendDecl(.function(makeFunction(
            symbol: matchingLookupEquals, name: "matchingListLookupEquals", params: [receiver, argument],
            body: [.returnValue(e(.intLiteral(1)))]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID, throwingDecl, lookupDecl, matchingDecl])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "1\n2\n1\n2\n[7-8-8]\n7, 8, 8\na+b\nhi\n0\n1\nlist lookup equals\n1\n-1\n0\n0\n1\nlist lookup equals\n1\n-1\n2\n0\n1\nlist lookup equals\n1\n-1\n2\n")
    }

    @Test
    func listLookupBridgeAritiesMatchRuntimeABI() {
        let names = ["__kk_list_index_of", "__kk_list_lastIndexOf", "__kk_list_last_index_of"]
        for name in names {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
            for target in [TargetTriple.wasmJS, .wasmWASI] {
                let context = WasmModuleContext(
                    kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                    symbols: nil, types: nil, isWASI: target.isWASI, target: target)
                for arity in [1, 3] { _ = context.emittedHelperIndex(for: name, argumentCount: arity) }
                #expect(context.unresolvedCallees == [1, 3].map {
                    WasmStubRecord(callee: name, argumentCount: $0, target: target, reason: .invalidArity)
                })
            }
        }
    }

    @Test
    func rendersSignedProgressionDirectionAndMagnitude() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let families = ["int","long","char"]
        let rangeNames = ["__kk_op_rangeTo","__kk_long_rangeTo","__kk_char_rangeTo"]
        for (kind,family) in families.enumerated() {
            for progression in [false,true] {
                let arity=progression ? 3:2
                let params=(0..<arity).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
                let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
                var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
                let range=call(progression ? "__kk_"+family+"_progression_fromClosedRange":rangeNames[kind],args,&body)
                body.append(.returnValue(range))
                function(Int32(kind*2+(progression ? 2:1)),"create"+String(kind*2+(progression ? 1:0)),params,body)
            }
        }
        let p=KIRParameter(symbol:SymbolID(rawValue:100),type:type), arg=arena.appendExpr(.symbolRef(p.symbol))
        for (idx,name) in ["__kk_wasm_range_to_string","kk_any_to_string"].enumerated() {
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(p.symbol))]
            let result=call(name,idx==0 ? [arg]:[arg,int(1)],&body)
            body.append(.returnValue(result));function(Int32(idx+20),"render"+String(idx),[p],body)
        }
        var uintBody: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p.symbol))]
        let uintText = call("kk_any_to_string", [arg, int(9)], &uintBody)
        uintBody.append(.returnValue(uintText))
        function(22, "renderTypedUInt", [p], uintBody)
        for (index, name) in ["kk_box_long_nonnull", "kk_box_ulong_nonnull"].enumerated() {
            var body: [KIRInstruction] = []
            let box = call(name, [int(Int64.min)], &body)
            body.append(.returnValue(box))
            function(Int32(index + 23), "uintTestSentinelBox" + String(index), [], body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const cases = [[0, "1", "5", "1", "1..5"], [0, "5", "1", "1", "5..1"], [0, "-5", "-1", "1", "-5..-1"], [1, "1", "5", "2", "1..5 step 2"], [1, "5", "1", "-2", "5 downTo 1 step 2"], [1, "5", "1", "2", "5..1 step 2"], [1, "1", "5", "-2", "1 downTo 5 step 2"], [1, "2", "2", "-1", "2 downTo 2 step 1"], [1, "-1", "-5", "-2", "-1 downTo -5 step 2"], [1, "-5", "-1", "2", "-5..-1 step 2"], [2, "1", "5", "1", "1..5"], [2, "5", "1", "1", "5..1"], [2, "-5", "-1", "1", "-5..-1"], [3, "1", "5", "2", "1..5 step 2"], [3, "5", "1", "-2", "5 downTo 1 step 2"], [3, "5", "1", "2", "5..1 step 2"], [3, "1", "5", "-2", "1 downTo 5 step 2"], [3, "2", "2", "-1", "2 downTo 2 step 1"], [3, "-1", "-5", "-2", "-1 downTo -5 step 2"], [3, "-5", "-1", "2", "-5..-1 step 2"], [3, "-4294967300", "-4294967304", "-2", "-4294967300 downTo -4294967304 step 2"], [4, "65", "70", "1", "A..F"], [4, "70", "65", "1", "F..A"], [4, "233", "233", "1", "é..é"], [5, "65", "69", "2", "A..E step 2"], [5, "69", "65", "-2", "E downTo A step 2"], [5, "69", "65", "2", "E..A step 2"], [5, "65", "69", "-2", "A downTo E step 2"], [5, "233", "233", "-1", "é downTo é step 1"], [5, "70", "65", "-1", "F downTo A step 1"]];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function read(e,p) {
            const v=new DataView(e.memory.buffer), ptr=Number(p);
            const data=Number(v.getBigInt64(ptr,true)), len=Number(v.getBigInt64(ptr+16,true));
            return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,data,len));
        }
        // These non-null Long endpoints must not render as the null sentinel.
        const min = -(1n << 63n);
        for (const [kind, first, last, step, expected] of [
            [2, min, min, 1n, "-9223372036854775808..-9223372036854775808"],
            [2, min, min + 1n, 1n, "-9223372036854775808..-9223372036854775807"],
            [3, min, min + 2n, 2n, "-9223372036854775808..-9223372036854775806 step 2"],
            [3, min + 2n, min, -2n, "-9223372036854775806 downTo -9223372036854775808 step 2"],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const obj = kind === 2 ? e.create2(first, last) : e.create3(first, last, step);
            assert.equal(read(e, e.render0(obj)), expected);
            assert.equal(read(e, e.render1(obj)), expected);
        }
        let failures=0;
        for(const [kind,f,l,s,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const args=[BigInt(f),BigInt(l)];
            if(kind%2)args.push(BigInt(s));
            const obj=e["create"+kind](...args);
            for(let route=0;route<2;++route) {
                const actual=read(e,e["render"+route](obj));
                if(actual!==expected){++failures;console.log(kind,f,l,s,route,actual,expected);}
            }
        }
        // Range endpoints and Int/Char steps use raw Int words even
        // when the numeric value equals an aligned flat String handle.
        const e=(await WebAssembly.instantiate(module)).exports;
        const collision=e.render0(e.create0(1n,2n));
        assert(collision>5n && collision<=2147483647n && (collision&7n)===0n);
        const colliding=[
          [e.create0(collision,collision),`${collision}..${collision}`],
          [e.create1(collision,collision,1n),`${collision}..${collision} step 1`],
          [e.create1(collision,collision,-1n),`${collision} downTo ${collision} step 1`],
          [e.create1(1n,1n,collision),`1..1 step ${collision}`],
          [e.create1(1n,1n,-collision),`1 downTo 1 step ${collision}`],
          [e.create5(65n,65n,collision),`A..A step ${collision}`],
          [e.create5(65n,65n,-collision),`A downTo A step ${collision}`],
          [e.create0(-2147483648n,2147483647n),"-2147483648..2147483647"],
        ];
        for(const [object,expected] of colliding) for(let route=0;route<2;++route)
            assert.equal(read(e,e["render"+route](object)),expected);
        console.log(cases.length*2+" cases, "+failures+" mismatches");
        assert.equal(failures,0);
        const uintProbe = (await WebAssembly.instantiate(module)).exports;
        const longSentinelBox = uintProbe.uintTestSentinelBox0();
        const ulongSentinelBox = uintProbe.uintTestSentinelBox1();
        const ordinaryString = uintProbe.render0(uintProbe.create0(1n, 2n));
        for (const word of [longSentinelBox, ulongSentinelBox, ordinaryString]) {
            assert(word > 0n && word <= 4294967295n && (word & 7n) === 0n);
            const at = Number(word);
            const before = Array.from(new Uint8Array(uintProbe.memory.buffer, at - 16, 40));
            assert.equal(read(uintProbe, uintProbe.renderTypedUInt(word)), String(word));
            assert.deepEqual(Array.from(new Uint8Array(uintProbe.memory.buffer, at - 16, 40)), before);
        }
        assert.equal(read(uintProbe, uintProbe.render1(longSentinelBox)), "-9223372036854775808");
        assert.equal(read(uintProbe, uintProbe.render1(ulongSentinelBox)), "9223372036854775808");
        assert.equal(read(uintProbe, uintProbe.render1(ordinaryString)), "1..2");
        for (const word of [0n, 1n, 2147483648n, 4294967295n])
            assert.equal(read(uintProbe, uintProbe.renderTypedUInt(word)), String(word));
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "60 cases, 0 mismatches\n")
    }

    @Test
    func decimalLongParsingPreservesSignedBoundaries() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let names = [
            "__kk_wasm_string_to_int", "__kk_string_toInt_flat",
            "__kk_wasm_string_to_int_or_null", "__kk_string_toIntOrNull_flat",
            "__kk_wasm_string_to_long", "__kk_string_toLong_flat",
            "__kk_wasm_string_to_long_or_null", "__kk_string_toLongOrNull_flat",
        ]
        let parameter = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        for (index, name) in names.enumerated() {
            let input = arena.appendExpr(.symbolRef(parameter.symbol))
            let result = arena.appendExpr(.unit), thrown = arena.appendExpr(.unit)
            let body: [KIRInstruction] = [
                .constValue(result: input, value: .symbolRef(parameter.symbol)),
                .storeGlobal(value: int(0), symbol: lastError),
                .call(callee: interner.intern(name), arguments: [input],
                      result: result, canThrow: true, thrownResult: thrown),
                .storeGlobal(value: thrown, symbol: lastError),
                .returnValue(result),
            ]
            function(Int32(index + 1), "parse\(index)", [parameter], body)
        }
        let inputs = ["0", "+0", "-0", "1", "-1", "+1", "2147483647", "-2147483648", "2147483648", "-2147483649", "9223372036854775799", "9223372036854775800", "9223372036854775801", "9223372036854775806", "9223372036854775807", "+9223372036854775807", "-9223372036854775807", "-9223372036854775808", "9223372036854775808", "-9223372036854775809", "-9223372036854775810", "9999999999999999999999999", "0009223372036854775807", "-0009223372036854775808", "+00042", "", "-", "+", " 1", "1 ", "12x", "--1", "0x10", "922337203685477581", "-922337203685477581"]
        for (index, text) in inputs.enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            function(Int32(index + 20), "input\(index)", [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let error = arena.appendExpr(.unit)
        function(81, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
        function(82, "numberErrorType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.NumberFormatException"))),
        ])
        function(83, "longType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Long"))),
        ])
        let unboxValue = arena.appendExpr(.symbolRef(parameter.symbol))
        let unboxed = arena.appendExpr(.unit)
        function(84, "unboxLong", [parameter], [
            .constValue(result: unboxValue, value: .symbolRef(parameter.symbol)),
            .call(callee: interner.intern("__kk_wasm_unbox_long"), arguments: [unboxValue],
                  result: unboxed, canThrow: false),
            .returnValue(unboxed),
        ])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e = (await WebAssembly.instantiate(module)).exports;
        // Official Kotlin 2.4.20 decimal Int/Long parser results.
        const expected = [["0","0"],["0","0"],["0","0"],["1","1"],["-1","-1"],["1","1"],["2147483647","2147483647"],["-2147483648","-2147483648"],[null,"2147483648"],[null,"-2147483649"],[null,"9223372036854775799"],[null,"9223372036854775800"],[null,"9223372036854775801"],[null,"9223372036854775806"],[null,"9223372036854775807"],[null,"9223372036854775807"],[null,"-9223372036854775807"],[null,"-9223372036854775808"],[null,null],[null,null],[null,null],[null,null],[null,"9223372036854775807"],[null,"-9223372036854775808"],["42","42"],[null,null],[null,null],[null,null],[null,null],[null,null],[null,null],[null,null],[null,null],[null,"922337203685477581"],[null,"-922337203685477581"]];
        let tested = 0;
        for (let i = 0; i < expected.length; ++i) {
            const input = e["input"+i]();
            for (let mode = 0; mode < 8; ++mode) {
                const numeric = expected[i][mode >= 4 ? 1 : 0];
                const nullable = mode % 4 >= 2;
                const value = e["parse"+mode](input), error=e.lastError();
                if (numeric !== null) {
                    if (mode >= 6 && numeric === "-9223372036854775808") {
                        assert.notEqual(value,-9223372036854775808n,"valid minimum must not be null");
                        const v=new DataView(e.memory.buffer);
                        assert.equal(v.getBigInt64(Number(value)-16,true),e.longType());
                        assert.equal(v.getBigInt64(Number(value)+16,true),BigInt(numeric));
                        assert.equal(e.unboxLong(value),BigInt(numeric));
                    } else {
                        assert.equal(value,BigInt(numeric),"value "+i+" mode "+mode);
                    }
                    assert.equal(error,0n);
                } else if (nullable) {
                    assert.equal(value,-9223372036854775808n);
                    assert.equal(error,0n);
                } else {
                    assert.equal(value,0n);
                    assert.notEqual(error,0n);
                    const v = new DataView(e.memory.buffer);
                    assert.equal(v.getBigInt64(Number(error)-16,true),e.numberErrorType());
                }
                ++tested;
            }
        }
        console.log(tested + " decimal ABI cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "280 decimal ABI cases\n")
    }

    @Test
    func runsFloatingPointIntrinsicsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let pi = e(), third = e(), rem = e(), half = e(), negZero = e()
        let negHalf = e(), big = e(), eq = e(), fsum = e(), toInt = e()
        let toDbl = e(), box = e(), tag = e(), tagBool = e()
        var body: [KIRInstruction] = []
        body.append(.constValue(result: tag, value: .intLiteral(1)))
        body.append(.constValue(result: tagBool, value: .intLiteral(2)))
        func printValue(_ v: KIRExprID, _ t: KIRExprID) {
            let s = e()
            body.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                              arguments: [v, t], result: s,
                              canThrow: false, thrownResult: nil))
            body.append(println(interner.intern("__kk_println_raw"), s))
        }
        body.append(.constValue(result: pi, value: .doubleLiteral(3.14)))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [pi], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.constValue(result: third, value: .doubleLiteral(3.0)))
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_ddiv"),
                          arguments: [e(.doubleLiteral(1.0)), third], result: rem,
                          canThrow: false, thrownResult: nil))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [rem], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_dmod"),
                          arguments: [e(.doubleLiteral(10.0)), third], result: rem,
                          canThrow: false, thrownResult: nil))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [rem], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.constValue(result: half, value: .floatLiteral(1.5)))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_float"),
                          arguments: [half], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.constValue(result: negZero, value: .doubleLiteral(-0.0)))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [negZero], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_dmul"),
                          arguments: [e(.doubleLiteral(0.5)), e(.doubleLiteral(-1.0))], result: negHalf,
                          canThrow: false, thrownResult: nil))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [negHalf], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.constValue(result: big, value: .doubleLiteral(1e10)))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [big], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_deq"),
                          arguments: [e(.doubleLiteral(1.5)), e(.doubleLiteral(1.5))], result: eq,
                          canThrow: false, thrownResult: nil))
        printValue(eq, tagBool)
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_fadd"),
                          arguments: [e(.floatLiteral(2.5)), e(.floatLiteral(0.25))], result: fsum,
                          canThrow: false, thrownResult: nil))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_float"),
                          arguments: [fsum], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.call(symbol: nil, callee: interner.intern("__kk_double_to_int"),
                          arguments: [e(.doubleLiteral(2.7))], result: toInt,
                          canThrow: false, thrownResult: nil))
        printValue(toInt, tag)
        body.append(.call(symbol: nil, callee: interner.intern("kk_int_to_double"),
                          arguments: [e(.intLiteral(3))], result: toDbl,
                          canThrow: false, thrownResult: nil))
        body.append(.call(symbol: nil, callee: interner.intern("kk_box_double_nonnull"),
                          arguments: [toDbl], result: box,
                          canThrow: false, thrownResult: nil))
        printValue(box, tag)
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "3.14\n0.3333333333333333\n1.0\n1.5\n-0.0\n-0.5\n1.0E10\ntrue\n2.75\n2\n3.0\n")
    }

    @Test
    func repeatPreservesSignedCountErrorsAndEmptySource() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 30)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
                  thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let parameter = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        for (index, text) in ["", "ab", "é😀"].enumerated() {
            let count = arena.appendExpr(.symbolRef(parameter.symbol))
            let input = arena.appendExpr(.stringLiteral(interner.intern(text)))
            var body: [KIRInstruction] = [
                .constValue(result: count, value: .symbolRef(parameter.symbol)),
                .constValue(result: input, value: .stringLiteral(interner.intern(text))),
                .storeGlobal(value: int(0), symbol: lastError),
            ]
            let thrown = arena.appendExpr(.unit)
            let result = call("__kk_wasm_string_repeat", [input, count], &body, thrown: thrown)
            body.append(.storeGlobal(value: thrown, symbol: lastError))
            body.append(.returnValue(result))
            function(Int32(index + 1), "probe\(index)", [parameter], body)
        }
        let error = arena.appendExpr(.unit)
        function(5, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
        let err = arena.appendExpr(.symbolRef(parameter.symbol))
        var body: [KIRInstruction] = [.constValue(result: err, value: .symbolRef(parameter.symbol))]
        let message = call("__kk_throwable_message", [err], &body)
        body.append(.returnValue(message))
        function(6, "message", [parameter], body)
        function(7, "argumentErrorType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.IllegalArgumentException"))),
        ])
        let second = KIRParameter(symbol: SymbolID(rawValue: 101), type: type)
        let helpers = [
            ("rawChar", "__kk_wasm_char_to_string", [parameter]),
            ("length", "kk_string_length", [parameter]),
            ("concat", "__kk_string_concat_flat", [parameter, second]),
            ("equals", "__kk_string_equals_flat", [parameter, second]),
            ("repeatValue", "__kk_wasm_string_repeat", [parameter, second]),
        ]
        for (index, (name, helper, params)) in helpers.enumerated() {
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var instructions: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = call(helper, args, &instructions)
            instructions.append(.returnValue(result))
            function(Int32(index + 8), name, params, instructions)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function text(e, p) {
            const v = new DataView(e.memory.buffer), ptr = Number(p);
            const data = Number(v.getBigInt64(ptr, true)), length = Number(v.getBigInt64(ptr + 16, true));
            return new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length));
        }
        let tested = 0;
        for (const i of [0,1,2]) for (const count of [-1n,-17n,-2147483648n]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e["probe" + i](count), 0n);
            assert.notEqual(e.lastError(), 0n);
            const view = new DataView(e.memory.buffer);
            assert.equal(view.getBigInt64(Number(e.lastError()) - 16, true), e.argumentErrorType());
            assert.equal(text(e,e.message(e.lastError())), "Count 'n' must be non-negative, but was " + count + ".");
            ++tested;
        }
        for (const [i,count,expected] of [
            [0,0n,""],[0,1n,""],[0,2147483647n,""],
            [1,0n,""],[1,1n,"ab"],[1,3n,"ababab"],
            [2,0n,""],[2,1n,"é😀"],[2,2n,"é😀é😀"],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e["probe" + i](count);
            assert.equal(e.lastError(), 0n);
            assert.equal(text(e,result), expected);
            ++tested;
        }
        const e = (await WebAssembly.instantiate(module)).exports;
        const low = e.rawChar(0xDE00n), high = e.rawChar(0xD83Dn);
        const reversed = e.concat(low, high);
        function bytes(p) {
            const v = new DataView(e.memory.buffer), ptr = Number(p);
            const data = Number(v.getBigInt64(ptr, true)), size = Number(v.getBigInt64(ptr + 16, true));
            return Array.from(new Uint8Array(e.memory.buffer, data, size));
        }
        const nonempty = e.probe2(1n);
        for (const input of [reversed, e.concat(e.concat(low, nonempty), high),
                             e.concat(high, low), high, low, nonempty]) {
            const original = bytes(input);
            let expected = e.probe0(0n);
            for (let n = 0; n <= 4; ++n) {
                const actual = e.repeatValue(input, BigInt(n));
                assert.equal(e.equals(actual, expected), 1n);
                assert.equal(e.length(actual), BigInt(n) * e.length(input));
                assert.deepEqual(bytes(actual), bytes(expected));
                assert.deepEqual(bytes(input), original);
                if (input === reversed && n > 0) {
                    assert.deepEqual(bytes(actual), [0xED, 0xB8, 0x80,
                        ...Array(n - 1).fill([0xF0, 0x9F, 0x98, 0x80]).flat(), 0xED, 0xA0, 0xBD]);
                }
                ++tested;
                expected = e.concat(expected, input);
            }
        }
        console.log(tested + " repeat cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "48 repeat cases\n")
    }

    @Test
    func runsStringHelpersUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func lit(_ s: String) -> KIRExprID { e(.stringLiteral(interner.intern(s))) }
        func int(_ v: Int64) -> KIRExprID { e(.intLiteral(v)) }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let r = e()
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: r,
                              canThrow: false, thrownResult: nil))
            return r
        }
        func printStr(_ name: String, _ args: [KIRExprID]) {
            body.append(println(interner.intern("__kk_println_raw"), call(name, args)))
        }
        func printInt(_ v: KIRExprID) {
            let s = e()
            body.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                              arguments: [v, int(1)], result: s,
                              canThrow: false, thrownResult: nil))
            body.append(println(interner.intern("__kk_println_raw"), s))
        }
        printStr("__kk_wasm_string_upper", [lit("Hello")])
        printStr("__kk_wasm_string_lower", [lit("HeLLo")])
        printStr("__kk_wasm_string_substring_to", [lit("Hello World"), int(0), int(5)])
        printStr("__kk_wasm_string_repeat", [lit("ab"), int(3)])
        printStr("__kk_wasm_string_trim", [lit("  pad  ")])
        printInt(call("__kk_wasm_string_index_of", [lit("Hello"), lit("ll"), int(0), int(0)]))
        printInt(call("__kk_wasm_string_last_index_of_nostart", [lit("Hello"), lit("l")]))
        printInt(call("__kk_wasm_string_contains_ic", [lit("Hello"), lit("ELL"), int(1)]))
        printInt(call("__kk_wasm_string_starts_with", [lit("Hello"), lit("He"), int(0)]))
        printInt(call("__kk_wasm_string_ends_with", [lit("Hello"), lit("lo"), int(0)]))
        printStr("__kk_wasm_string_replace", [lit("Hello"), lit("l"), lit("L"), int(0)])
        printStr("__kk_wasm_string_replace_first", [lit("Hello"), lit("l"), lit("L"), int(0)])
        printStr("__kk_wasm_string_replace_char", [lit("Hello"), int(0x6C), int(0x4C), int(0)])
        printStr("__kk_wasm_string_reversed", [lit("abc")])
        printInt(call("__kk_wasm_string_is_blank", [lit("  ")]))
        let list = call("__kk_wasm_string_split", [lit("a,b,c"), lit(",")])
        printInt(call("__kk_list_size", [list]))
        // substring(0, 10) on "abc" throws StringIndexOutOfBoundsException —
        // declared under `java.lang` in the bundled stdlib, so the catch
        // token's nominal payload must hash that fqName, not `kotlin.*`.
        let slot = e(), isMatch = e(), caught = e(), sMiss = e()
        let catchLabel: Int32 = 60, doneLabel: Int32 = 61
        body.append(.call(symbol: nil, callee: interner.intern("__kk_wasm_string_substring_to"),
                          arguments: [lit("abc"), int(0), int(10)], result: e(),
                          canThrow: true, thrownResult: slot))
        body.append(.jumpIfNotNull(value: slot, target: catchLabel))
        body.append(.constValue(result: sMiss, value: .stringLiteral(interner.intern("miss"))))
        body.append(println(interner.intern("__kk_println_raw"), sMiss))
        body.append(.jump(doneLabel))
        body.append(.label(catchLabel))
        body.append(.call(symbol: nil, callee: interner.intern("kk_op_is"),
                          arguments: [slot, int(7_519_185_036_922_649_094)], result: isMatch,
                          canThrow: false, thrownResult: nil))
        body.append(.constValue(result: caught, value: .stringLiteral(interner.intern("SIOOB"))))
        body.append(println(interner.intern("__kk_println_raw"), caught))
        body.append(.label(doneLabel))
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "HELLO\nhello\nHello\nababab\npad\n2\n3\n1\n1\n1\nHeLLo\nHeLlo\nHeLLo\ncba\n1\n3\nSIOOB\n")
    }

    @Test
    func stringPaddingUsesUtf16LengthAndRejectsNegativeTargets() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
                  thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        for (index, text) in ["ab", "é😀", " \t é😀 \t ", "", "é", "😀"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            var body: [KIRInstruction] = [.constValue(result: value, value: literal)]
            // A byte-sliced string can have a legacy header length in bytes.
            let input = index == 2 ? call("__kk_wasm_string_trim", [value], &body) : value
            body.append(.returnValue(input))
            function(Int32(index + 1), "input\(index)", [], body)
        }
        // Construct isolated surrogate code units through the existing raw
        // Char renderer, since Swift String cannot hold them directly.
        for (index, unit) in [Int64(0xDE00), Int64(0xD83D)].enumerated() {
            var body: [KIRInstruction] = []
            let input = call("__kk_wasm_char_to_string", [int(unit)], &body)
            body.append(.returnValue(input))
            function(Int32(index + 7), "input\(index + 6)", [], body)
        }
        let parameters = (0..<3).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
        for (index, name) in ["__kk_wasm_string_pad_start", "__kk_wasm_string_pad_end"].enumerated() {
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(arguments, parameters).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            body.append(.storeGlobal(value: int(0), symbol: lastError))
            let thrown = arena.appendExpr(.unit)
            let result = call(name, arguments, &body, thrown: thrown)
            body.append(.storeGlobal(value: thrown, symbol: lastError))
            body.append(.returnValue(result))
            function(Int32(index + 10), "pad\(index)", parameters, body)
        }
        let error = arena.appendExpr(.unit)
        function(20, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
        function(21, "argumentErrorType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.IllegalArgumentException"))),
        ])
        for (i, name) in ["__kk_throwable_message", "kk_string_length"].enumerated() {
            let parameter = parameters[0]
            let value = arena.appendExpr(.symbolRef(parameter.symbol))
            var body: [KIRInstruction] = [.constValue(result: value, value: .symbolRef(parameter.symbol))]
            let result = call(name, [value], &body)
            body.append(.returnValue(result))
            function(Int32(i + 22), i == 0 ? "message" : "length", [parameter], body)
        }
        let binaryParams = Array(parameters.prefix(2))
        for (index, name) in ["__kk_string_equals_flat", "__kk_string_concat_flat"].enumerated() {
            let arguments = binaryParams.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(arguments, binaryParams).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = call(name, arguments, &body)
            body.append(.returnValue(result))
            function(Int32(index + 24), index == 0 ? "equals" : "concat", binaryParams, body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e = (await WebAssembly.instantiate(module)).exports;
        function units(p) {
            const v = new DataView(e.memory.buffer), ptr = Number(p);
            const data = Number(v.getBigInt64(ptr,true)), length = Number(v.getBigInt64(ptr+16,true));
            const bytes = new Uint8Array(e.memory.buffer,data,length), result = [];
            for(let i=0;i<length;){
                let cp=bytes[i],width=1;
                if(cp>=0xF0){width=4;cp&=7;} else if(cp>=0xE0){width=3;cp&=15;} else if(cp>=0xC0){width=2;cp&=31;}
                for(let j=1;j<width;++j)cp=(cp<<6)|(bytes[i+j]&63);
                if(cp>0xFFFF){cp-=0x10000;result.push(0xD800+(cp>>10),0xDC00+(cp&1023));}else result.push(cp);
                i+=width;
            }
            return result;
        }
        const expected = [[0,0,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[0,0,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[0,0,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[0,0,0,120,[97,98],true],[0,0,2,120,[97,98],true],[0,0,3,120,[120,97,98],false],[0,0,4,120,[120,120,97,98],false],[0,0,5,35486,[35486,35486,35486,97,98],false],[0,0,5,55296,[55296,55296,55296,97,98],false],[0,1,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[0,1,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[0,1,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[0,1,0,120,[97,98],true],[0,1,2,120,[97,98],true],[0,1,3,120,[97,98,120],false],[0,1,4,120,[97,98,120,120],false],[0,1,5,35486,[97,98,35486,35486,35486],false],[0,1,5,55296,[97,98,55296,55296,55296],false],[1,0,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[1,0,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[1,0,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[1,0,0,120,[233,55357,56832],true],[1,0,2,120,[233,55357,56832],true],[1,0,3,120,[233,55357,56832],true],[1,0,4,120,[120,233,55357,56832],false],[1,0,5,35486,[35486,35486,233,55357,56832],false],[1,0,5,55296,[55296,55296,233,55357,56832],false],[1,1,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[1,1,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[1,1,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[1,1,0,120,[233,55357,56832],true],[1,1,2,120,[233,55357,56832],true],[1,1,3,120,[233,55357,56832],true],[1,1,4,120,[233,55357,56832,120],false],[1,1,5,35486,[233,55357,56832,35486,35486],false],[1,1,5,55296,[233,55357,56832,55296,55296],false],[2,0,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[2,0,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[2,0,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[2,0,0,120,[233,55357,56832],true],[2,0,2,120,[233,55357,56832],true],[2,0,3,120,[233,55357,56832],true],[2,0,4,120,[120,233,55357,56832],false],[2,0,5,35486,[35486,35486,233,55357,56832],false],[2,0,5,55296,[55296,55296,233,55357,56832],false],[2,1,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[2,1,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[2,1,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[2,1,0,120,[233,55357,56832],true],[2,1,2,120,[233,55357,56832],true],[2,1,3,120,[233,55357,56832],true],[2,1,4,120,[233,55357,56832,120],false],[2,1,5,35486,[233,55357,56832,35486,35486],false],[2,1,5,55296,[233,55357,56832,55296,55296],false],[3,0,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[3,0,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[3,0,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[3,0,0,120,[],true],[3,0,2,120,[120,120],false],[3,0,3,120,[120,120,120],false],[3,0,4,120,[120,120,120,120],false],[3,0,5,35486,[35486,35486,35486,35486,35486],false],[3,0,5,55296,[55296,55296,55296,55296,55296],false],[3,1,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[3,1,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[3,1,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[3,1,0,120,[],true],[3,1,2,120,[120,120],false],[3,1,3,120,[120,120,120],false],[3,1,4,120,[120,120,120,120],false],[3,1,5,35486,[35486,35486,35486,35486,35486],false],[3,1,5,55296,[55296,55296,55296,55296,55296],false],[4,0,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[4,0,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[4,0,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[4,0,0,120,[233],true],[4,0,2,120,[120,233],false],[4,0,3,120,[120,120,233],false],[4,0,4,120,[120,120,120,233],false],[4,0,5,35486,[35486,35486,35486,35486,233],false],[4,0,5,55296,[55296,55296,55296,55296,233],false],[4,1,-1,120,"IllegalArgumentException","Desired length -1 is less than zero."],[4,1,-17,120,"IllegalArgumentException","Desired length -17 is less than zero."],[4,1,-2147483648,120,"IllegalArgumentException","Desired length -2147483648 is less than zero."],[4,1,0,120,[233],true],[4,1,2,120,[233,120],false],[4,1,3,120,[233,120,120],false],[4,1,4,120,[233,120,120,120],false],[4,1,5,35486,[233,35486,35486,35486,35486],false],[4,1,5,55296,[233,55296,55296,55296,55296],false]];
        for (const [i, mode, length, pad, text, identity] of expected) {
            const input = e["input"+i]();
            const result = e["pad"+mode](input, BigInt(length), BigInt(pad));
            if (length < 0) {
                const error=e.lastError(), v=new DataView(e.memory.buffer);
                assert.equal(result,0n);assert.notEqual(error,0n);
                assert.equal(v.getBigInt64(Number(error)-16,true),e.argumentErrorType());
                assert.equal(String.fromCharCode(...units(e.message(error))),identity);
            } else {
                assert.equal(e.lastError(),0n);
                assert.deepEqual(units(result),text);
                assert.equal(e.length(result),BigInt(text.length));
                assert.equal(result===input,identity);
            }
        }
        const canonical = e.input5(), low = e.input6(), high = e.input7();
        for (const [mode, input, pad, target, reference] of [
            [0, low, 0xD83D, 2, canonical],
            [1, high, 0xDE00, 2, canonical],
            [0, low, 0xD83D, 3, e.concat(high, canonical)],
            [1, high, 0xDE00, 3, e.concat(canonical, low)],
        ]) {
            const result = e["pad"+mode](input, BigInt(target), BigInt(pad));
            assert.equal(e.lastError(), 0n);
            assert.deepEqual(units(result), units(reference));
            assert.equal(e.length(result), BigInt(target));
            assert.equal(e.equals(result, reference), 1n);
        }
        console.log(expected.length+" pad cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "90 pad cases\n")
    }

    @Test
    func checkedErasedStructuralEqualityPropagatesCallbackAndClearsThrownState() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        var body: [KIRInstruction] = []
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        func int(_ value: Int64) -> KIRExprID { e(.intLiteral(value)) }
        func call(_ callee: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = e()
            body.append(.call(callee: interner.intern(callee), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        let receiver = call("__kk_illegal_state_exception_new", [])
        let other = call("kk_object_new", [int(1), int(54321)])
        _ = call("kk_object_register_equals_override", [receiver, e(.symbolRef(throwingEquals))])
        let thrown = e()
        let result = call("__kk_structural_eq_throwing", [receiver, other], thrown: thrown)
        printInt(call("kk_op_eq", [thrown, receiver]))
        printInt(result)

        let ordinaryThrown = e()
        let equal = call("__kk_structural_eq_throwing", [int(7), int(7)], thrown: ordinaryThrown)
        printInt(equal)
        printInt(call("kk_op_eq", [ordinaryThrown, int(0)]))
        let different = call("__kk_structural_eq_throwing", [int(7), int(8)], thrown: ordinaryThrown)
        printInt(different)
        printInt(call("kk_op_eq", [ordinaryThrown, int(0)]))
        body.append(.returnUnit)

        let main = arena.appendDecl(.function(makeFunction(
            symbol: mainSymbol, name: "main", params: [], body: body
        )))
        let receiverParam = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argumentParam = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let callback = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingEquals", params: [receiverParam, argumentParam],
            body: [.rethrow(value: e(.symbolRef(receiverParam.symbol)))]
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [main, callback])], arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n0\n1\n1\n0\n1\n")
    }

    @Test
    func checkedListEqualityStopsAfterThrowAndKeepsOrdinaryStructuralEquality() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        let laterEquals = SymbolID(rawValue: 3)
        var body: [KIRInstruction] = []
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        func int(_ value: Int64) -> KIRExprID { e(.intLiteral(value)) }
        func call(_ callee: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = e()
            body.append(.call(callee: interner.intern(callee), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        func list(_ values: [KIRExprID]) -> KIRExprID {
            let array = call("kk_array_new", [int(Int64(values.count))])
            for (index, value) in values.enumerated() {
                _ = call("kk_array_set", [array, int(Int64(index)), value])
            }
            return call("__kk_list_of", [array, int(Int64(values.count))])
        }
        let first = call("__kk_illegal_state_exception_new", [])
        let later = call("kk_object_new", [int(1), int(54321)])
        let other = call("kk_object_new", [int(1), int(54322)])
        _ = call("kk_object_register_equals_override", [first, e(.symbolRef(throwingEquals))])
        _ = call("kk_object_register_equals_override", [later, e(.symbolRef(laterEquals))])
        let left = list([first, later])
        let right = list([other, other])
        let thrown = e()
        let equal = call("__kk_structural_eq_throwing", [left, right], thrown: thrown)
        printInt(call("kk_op_eq", [thrown, first]))
        printInt(equal)
        let nested = call("__kk_structural_eq_throwing", [list([left]), list([right])], thrown: thrown)
        printInt(call("kk_op_eq", [thrown, first]))
        printInt(nested)
        let checked = call("__kk_structural_eq_throwing", [list([int(7), int(8)]), list([int(7), int(8)])], thrown: thrown)
        printInt(checked)
        printInt(call("kk_op_eq", [thrown, int(0)]))
        printInt(call("kk_structural_eq", [list([int(7), int(8)]), list([int(7), int(8)])]))
        body.append(.returnUnit)

        let main = arena.appendDecl(.function(makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)))
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argument = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let firstCallback = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "firstEquals", params: [receiver, argument],
            body: [.rethrow(value: e(.symbolRef(receiver.symbol)))]
        )))
        let laterReceiver = KIRParameter(symbol: SymbolID(rawValue: 12), type: TypeID(rawValue: 0))
        let laterArgument = KIRParameter(symbol: SymbolID(rawValue: 13), type: TypeID(rawValue: 0))
        let laterCallback = arena.appendDecl(.function(makeFunction(
            symbol: laterEquals, name: "laterEquals", params: [laterReceiver, laterArgument],
            body: [
                println(interner.intern("__kk_println_raw"), e(.stringLiteral(interner.intern("later invoked")))),
                .returnValue(int(1)),
            ]
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [main, firstCallback, laterCallback])],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n0\n1\n0\n1\n1\n1\n")
    }

    @Test
    func runsStructuralEqualityAndTextHelpersUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func lit(_ s: String) -> KIRExprID { e(.stringLiteral(interner.intern(s))) }
        func int(_ v: Int64) -> KIRExprID { e(.intLiteral(v)) }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let r = e()
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: r,
                              canThrow: false, thrownResult: nil))
            return r
        }
        func printInt(_ v: KIRExprID) {
            let s = e()
            body.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                              arguments: [v, int(1)], result: s,
                              canThrow: false, thrownResult: nil))
            body.append(println(interner.intern("__kk_println_raw"), s))
        }
        func printStr(_ v: KIRExprID) {
            body.append(println(interner.intern("__kk_println_raw"), v))
        }
        func listOf(_ elems: [KIRExprID]) -> KIRExprID {
            let arr = call("kk_array_new", [int(Int64(elems.count))])
            for (i, v) in elems.enumerated() {
                _ = call("kk_array_set", [arr, int(Int64(i)), v])
            }
            return call("__kk_list_of", [arr, int(Int64(elems.count))])
        }
        func setOf(_ elems: [KIRExprID]) -> KIRExprID {
            let arr = call("kk_array_new", [int(Int64(elems.count))])
            for (i, v) in elems.enumerated() {
                _ = call("kk_array_set", [arr, int(Int64(i)), v])
            }
            return call("__kk_set_of", [arr, int(Int64(elems.count))])
        }
        func boxOf(_ helper: String, _ elems: [KIRExprID]) -> KIRExprID {
            let arr = call("kk_array_new", [int(Int64(elems.count))])
            for (i, v) in elems.enumerated() {
                _ = call("kk_array_set", [arr, int(Int64(i)), v])
            }
            return call(helper, [arr, int(Int64(elems.count))])
        }
        let nullS = int(Int64.min)
        let l12 = listOf([int(1), int(2)])
        let l12b = listOf([int(1), int(2)])
        let l21 = listOf([int(2), int(1)])
        let l123 = listOf([int(1), int(2), int(3)])
        let s12 = setOf([int(1), int(2)])
        let s21 = setOf([int(2), int(1)])
        let s13 = setOf([int(1), int(3)])
        let lAB = listOf([lit("a"), lit("b")])
        let lABb = listOf([lit("a"), lit("b")])
        let lNested = listOf([l12]), lNestedB = listOf([l12b])
        let al12 = boxOf("__kk_array_list_of", [int(1), int(2)])
        let lhs21 = boxOf("__kk_linked_hash_set_of", [int(2), int(1)])
        printInt(call("kk_structural_eq", [l12, l12b]))
        printInt(call("kk_structural_eq", [s12, s21]))
        printInt(call("kk_structural_eq", [s12, s13]))
        printInt(call("kk_structural_eq", [s12, l12]))
        printInt(call("kk_structural_eq", [l12, l21]))
        printInt(call("kk_structural_eq", [lAB, lABb]))
        printInt(call("kk_structural_eq", [lNested, lNestedB]))
        printInt(call("kk_structural_eq", [l12, l123]))
        printInt(call("kk_structural_eq", [nullS, nullS]))
        printInt(call("kk_structural_eq", [l12, nullS]))
        printInt(call("kk_structural_ne", [l12, l12b]))
        printInt(call("kk_structural_eq", [l12, al12]))
        printInt(call("kk_structural_eq", [s12, lhs21]))
        let clobbered = boxOf("__kk_linked_hash_set_of", [int(2), int(1)])
        for slot in [Int64(16), Int64(17)] {
            let symRef = e()
            body.append(.constValue(result: symRef,
                                    value: .symbolRef(SymbolID(rawValue: 999_999))))
            _ = call("__kk_object_register_vtable_method", [clobbered, int(slot), symRef])
        }
        printStr(call("kk_any_member_to_string", [clobbered]))
        printInt(call("kk_any_member_hashCode", [clobbered]))
        printInt(call("kk_any_member_equals", [l12, al12]))
        let dbl = call("__kk_string_toDouble_flat", [lit("3.5")])
        let ds = e()
        body.append(.call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                          arguments: [dbl, int(6)], result: ds,
                          canThrow: false, thrownResult: nil))
        printStr(ds)
        printInt(call("kk_structural_eq",
                      [call("__kk_string_toDoubleOrNull_flat", [lit("x")]), nullS]))
        printInt(call("__kk_string_toInt_flat", [lit("42")]))
        printInt(call("__kk_wasm_string_to_boolean", [lit("true")]))
        printStr(call("__kk_wasm_string_substring_after_char",
                      [lit("a=b=c"), int(0x3D)]))
        printStr(call("__kk_wasm_string_substring_before_last_char",
                      [lit("a=b=c"), int(0x3D)]))
        printInt(call("__kk_list_size",
                      [call("__kk_wasm_string_lines", [lit("a\nb\nc")])]))
        let slot = e(), caught = e(), sMiss = e()
        let catchLabel: Int32 = 70, doneLabel: Int32 = 71
        body.append(.call(symbol: nil, callee: interner.intern("__kk_wasm_todo"),
                          arguments: [lit("later")], result: e(),
                          canThrow: true, thrownResult: slot))
        body.append(.jumpIfNotNull(value: slot, target: catchLabel))
        body.append(.constValue(result: sMiss, value: .stringLiteral(interner.intern("miss"))))
        body.append(println(interner.intern("__kk_println_raw"), sMiss))
        body.append(.jump(doneLabel))
        body.append(.label(catchLabel))
        body.append(.call(symbol: nil, callee: interner.intern("__kk_throwable_toString"),
                          arguments: [slot], result: caught,
                          canThrow: false, thrownResult: nil))
        body.append(println(interner.intern("__kk_println_raw"), caught))
        body.append(.label(doneLabel))
        let slot2 = e(), caught2 = e()
        let catch2Label: Int32 = 72, done2Label: Int32 = 73
        body.append(.call(symbol: nil, callee: interner.intern("__kk_wasm_error"),
                          arguments: [lit("boom")], result: e(),
                          canThrow: true, thrownResult: slot2))
        body.append(.jumpIfNotNull(value: slot2, target: catch2Label))
        body.append(.constValue(result: sMiss, value: .stringLiteral(interner.intern("miss"))))
        body.append(println(interner.intern("__kk_println_raw"), sMiss))
        body.append(.jump(done2Label))
        body.append(.label(catch2Label))
        body.append(.call(symbol: nil, callee: interner.intern("__kk_throwable_toString"),
                          arguments: [slot2], result: caught2,
                          canThrow: false, thrownResult: nil))
        body.append(println(interner.intern("__kk_println_raw"), caught2))
        body.append(.label(done2Label))
        let throwingElement = call("__kk_illegal_state_exception_new", [])
        let leftSet = setOf([throwingElement, int(2)])
        let rightSet = setOf([int(3), int(2)])
        _ = call("kk_object_register_equals_override", [
            throwingElement, e(.symbolRef(throwingEquals)),
        ])
        let setResult = e(), setThrown = e()
        body.append(.call(callee: interner.intern("kk_structural_eq"),
                          arguments: [leftSet, rightSet], result: setResult,
                          canThrow: true, thrownResult: setThrown))
        printInt(call("kk_op_eq", [setThrown, throwingElement]))
        printInt(setResult)
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argument = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let throwingDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingSetElementEquals", params: [receiver, argument],
            body: [
                println(interner.intern("__kk_println_raw"), lit("set element equals")),
                .rethrow(value: e(.symbolRef(receiver.symbol))),
            ]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID, throwingDecl])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "1\n1\n0\n0\n0\n1\n1\n0\n1\n0\n0\n1\n1\n[2, 1]\n3\n1\n3.5\n1\n42\n1\nb=c\na=b\n3\nkotlin.NotImplementedError: An operation is not implemented: later\njava.lang.IllegalStateException: boom\nset element equals\n1\n0\n")
    }

    @Test
    func emptyStringSplitProducesUTF16FieldsAndBoundaryEmpties() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let params = (0..<2).map { KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type) }
        for (idx, method) in ["__kk_string_split","__kk_wasm_string_split","__kk_list_get","__kk_string_concat_flat"].enumerated() {
            let args=params.map {arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map {.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            let result=call(method,args,&body)
            body.append(.returnValue(result));function(Int32(idx+1),"binary"+String(idx),params,body)
        }
        for (idx, method) in ["__kk_list_size","__kk_wasm_char_to_string"].enumerated() {
            let arg=arena.appendExpr(.symbolRef(params[0].symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(params[0].symbol))]
            let result=call(method,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+6),"unary"+String(idx),[params[0]],body)
        }
        let value=arena.appendExpr(.stringLiteral(interner.intern("")))
        function(10,"empty",[],[.constValue(result:value,value:.stringLiteral(interner.intern(""))),.returnValue(value)])
        let replaceParams = (0..<4).map {
            KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
        }
        let replaceArgs = replaceParams.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var replaceBody: [KIRInstruction] = zip(replaceArgs, replaceParams).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let replaced = call("__kk_wasm_string_replace_first_char", replaceArgs, &replaceBody)
        replaceBody.append(.returnValue(replaced))
        function(11, "replaceFirstChar", replaceParams, replaceBody)
        let stringReplaceArgs = replaceParams.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var stringReplaceBody: [KIRInstruction] = zip(stringReplaceArgs, replaceParams).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let stringReplacement = call("__kk_wasm_string_replace_first", stringReplaceArgs, &stringReplaceBody)
        stringReplaceBody.append(.returnValue(stringReplacement))
        function(13, "replaceFirstString", replaceParams, stringReplaceBody)
        let equalArgs = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var equalBody: [KIRInstruction] = zip(equalArgs, params).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let equal = call("__kk_string_equals_flat", equalArgs, &equalBody)
        equalBody.append(.returnValue(equal))
        function(12, "equals", params, equalBody)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        // Official Kotlin 2.4.20, UTF-16 code units for each split field.
        const cases = [[[], [], [[], []]], [[65], [], [[], [65], []]], [[65, 66, 67], [], [[], [65], [66], [67], []]], [[0], [], [[], [0], []]], [[233], [], [[], [233], []]], [[160, 12288], [], [[], [160], [12288], []]], [[55357, 56832], [], [[], [55357], [56832], []]], [[55296], [], [[], [55296], []]], [[57343], [], [[], [57343], []]], [[55296, 65, 57343], [], [[], [55296], [65], [57343], []]], [[65, 233, 55357, 56832, 66], [], [[], [65], [233], [55357], [56832], [66], []]], [[55296, 55296, 56320, 56320], [], [[], [55296], [55296], [56320], [56320], []]], [[97, 44, 98], [44], [[97], [98]]], [[44, 97, 44], [44], [[], [97], []]], [[44, 44], [44], [[], [], []]], [[], [44], [[]]], [[97, 98], [44], [[97, 98]]], [[233, 97, 233], [233], [[], [97], []]], [[55357, 56832, 97, 55357, 56832], [55357, 56832], [[], [97], []]], [[0, 65, 0], [0], [[], [65], []]]];
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function make(e, units) {
            let v=e.empty();
            for(const c of units) v=e.binary3(v,e.unary1(BigInt(c)));
            return v;
        }
        function read(e, ptr) {
            const v=new DataView(e.memory.buffer), p=Number(ptr);
            const data=Number(v.getBigInt64(p,true)), len=Number(v.getBigInt64(p+16,true));
            const b=new Uint8Array(e.memory.buffer,data,len), units=[];
            for(let i=0;i<len;) {
                let cp=b[i++], width=1;
                if(cp>=0xF0){width=4;cp&=7;}
                else if(cp>=0xE0){width=3;cp&=15;}
                else if(cp>=0xC0){width=2;cp&=31;}
                else if(cp>=0x80) throw Error("invalid leading byte");
                for(let j=1;j<width;++j){if(i>=len||(b[i]&0xC0)!==0x80)throw Error("invalid continuation");cp=(cp<<6)|(b[i++]&63);}
                if(cp>0xFFFF){cp-=0x10000;units.push(0xD800+(cp>>10),0xDC00+(cp&1023));}
                else units.push(cp);
            }
            return units;
        }
        let failures=0;
        for(const [source,delimiter,expected] of cases){
            for(let m=0;m<2;++m){
                const e=(await WebAssembly.instantiate(module)).exports;
                const result=e["binary"+m](make(e,source),make(e,delimiter));
                try {
                    const fields=[];
                    for(let i=0n;i<e.unary0(result);++i)fields.push(read(e,e.binary2(result,i)));
                    assert.deepEqual(fields,expected);
                } catch(err){++failures;console.log(JSON.stringify([source,delimiter,m,String(err)]));}
            }
        }
        console.log(cases.length*2+" cases, "+failures+" mismatches");
        assert.equal(failures,0);
        for (const [source, oldChar, newChar, ignoreCase, expected, noMatch] of [
            [[55357,56832],55357,65,0,[65,56832],false],
            [[55357,56832],56832,65,0,[55357,65],false],
            [[55357,56832,55357,56832],55357,65,0,[65,56832,55357,56832],false],
            [[55357,65],65,56832,0,[55357,56832],false],
            [[65,56832],65,55357,0,[55357,56832],false],
            [[55357,97],65,56832,1,[55357,56832],false],
            [[55357,97],65,56832,0,[55357,97],true],
            [[65],55357,66,0,[65],true],
            [[],55357,56832,0,[],true],
            [[97,65],65,66,1,[66,65],false],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const input = make(e, source);
            const result = e.replaceFirstChar(input, BigInt(oldChar), BigInt(newChar), BigInt(ignoreCase));
            assert.deepEqual(read(e,result),expected);
            assert.equal(e.equals(result,make(e,expected)),1n, "canonical WTF-8 bytes");
            if (noMatch) assert.equal(result,input);
            assert.deepEqual(read(e,input),source);
        }
        // Official Kotlin 2.4.20 String.replaceFirst, folded cases and
        // unchanged ordinary case-sensitive controls, in UTF-16 code units.
        for (const [source, oldValue, newValue, ignoreCase, expected] of [
            [[233,201,233],[201],[88],0,[233,88,233]],
            [[233,201,233],[201],[88],1,[88,201,233]],
            [[120,931,962,963],[963],[937],0,[120,931,962,937]],
            [[120,931,962,963],[963],[937],1,[120,937,962,963]],
            [[305,304,105],[73],[88],0,[305,304,105]],
            [[305,304,105],[73],[88],1,[88,304,105]],
            [[120,8490,75,107],[107],[81],0,[120,8490,75,81]],
            [[120,8490,75,107],[107],[81],1,[120,81,75,107]],
            [[120,55297,56320,55297,56360],[55297,56360],[65],0,[120,55297,56320,65]],
            [[120,55297,56320,55297,56360],[55297,56360],[65],1,[120,65,55297,56360]],
            [[120,55297,56496,55297,56536],[55297,56536],[66],0,[120,55297,56496,66]],
            [[120,55297,56496,55297,56536],[55297,56536],[66],1,[120,66,55297,56536]],
            [[97,201,233],[233],[55357,56832],0,[97,201,55357,56832]],
            [[97,201,233],[233],[55357,56832],1,[97,55357,56832,233]],
            [[97,65],[65],[66],0,[97,66]],
            [[97,65],[65],[66],1,[66,65]],
            [[223],[83,83],[88],0,[223]],
            [[223],[83,83],[88],1,[223]],
            [[120],[233],[81],0,[120]],
            [[120],[233],[81],1,[120]],
            [[],[201],[88],0,[]],
            [[],[201],[88],1,[]],
            [[55357,56832],[],[42],0,[42,55357,56832]],
            [[55357,56832],[],[42],1,[42,55357,56832]],
            [[55357,56832],[56832],[65],1,[55357,65]],
            [[55357,56832],[55357],[65],1,[65,56832]],
            [[55357,65],[97],[56832],1,[55357,56832]],
            [[65,56832],[97],[55357],1,[55357,56832]],
            [[120,55297,56320,55297],[55297,56360],[90],1,[120,90,55297]],
            [[120,55297,56320,56320],[55297,56360],[90],1,[120,90,56320]],
            [[120,0,201],[233],[0],0,[120,0,201]],
            [[120,0,201],[233],[0],1,[120,0,0]],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const input = make(e, source);
            const old = make(e, oldValue), replacement = make(e, newValue);
            const result = e.replaceFirstString(input, old, replacement, BigInt(ignoreCase));
            assert.deepEqual(read(e,result),expected);
            assert.equal(e.equals(result,make(e,expected)),1n, "canonical WTF-8 bytes");
            // Every replacement in this corpus differs from the searched value;
            // unchanged nonempty-needle results therefore indicate no match.
            if (oldValue.length > 0 && expected.length === source.length && expected.every((unit,i) => unit === source[i])) {
                assert.equal(result,input);
            }
            assert.deepEqual(read(e,input),source);
            assert.deepEqual(read(e,old),oldValue);
            assert.deepEqual(read(e,replacement),newValue);
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "40 cases, 0 mismatches\n")
    }

    @Test
    func throwableRenderingDistinguishesNullRepresentationsFromEmptyMessage() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .intLiteral(value)))
            return result
        }
        func text(_ value: String) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.constValue(result: result, value: .stringLiteral(interner.intern(value))))
            return result
        }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }

        for (factory, noArgFactory, message) in [
            ("__kk_throwable_new", "__kk_throwable_new", "é🙂"),
            ("kk_negative_array_size_exception_new_message", "kk_negative_array_size_exception_new", "-1"),
            ("__kk_illegal_state_exception_new_message", "__kk_illegal_state_exception_new", "boom"),
        ] {
            let messages = [int(0), int(Int64.min), text(""), text(message)]
            let absent = call(noArgFactory, factory == noArgFactory ? [messages[0]] : [])
            let values = [absent] + messages.dropFirst().map { call(factory, [$0]) }
            for value in values {
                let rendered = call("__kk_throwable_toString", [value])
                body.append(println(interner.intern("__kk_println_raw"), rendered))
            }
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let decl = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: mainSymbol,
            target: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        try #require(wasm.stubbedCallees.isEmpty)
        let run = try runUnderNode(wasm.bytes)
        #expect(run?.status == 0)
        let expected = [("Throwable", "é🙂"), ("NegativeArraySizeException", "-1"), ("IllegalStateException", "boom")].flatMap { name, message in
            let qualifiedName = "java.lang." + name
            return [qualifiedName, qualifiedName, qualifiedName + ": ", qualifiedName + ": " + message]
        }.joined(separator: "\n") + "\n"
        #expect(run?.stdout == expected)
    }

    @Test
    func intProgressionSumReturnsWrappedSignedInt() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        for (index, nominal, helper) in [
            (Int32(13), "kotlin.UByteArray", "__kk_wasm_prim_array_sum_ubyte"),
            (Int32(15), "kotlin.UShortArray", "__kk_wasm_prim_array_sum_ushort"),
        ] {
            let parameter = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
            let raw = arena.appendExpr(.symbolRef(parameter.symbol))
            let array = arena.appendExpr(.unit)
            let tagged = arena.appendExpr(.unit)
            let tag = arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID(nominal)))
            let newArray = makeFunction(symbol: SymbolID(rawValue: index), name: "newNarrow" + String(index),
                                        params: [parameter], body: [
                .constValue(result: raw, value: .symbolRef(parameter.symbol)),
                .call(callee: interner.intern("kk_array_new"), arguments: [raw], result: array, canThrow: false),
                .call(callee: interner.intern("kk_array_tag_type"), arguments: [array, tag], result: tagged, canThrow: false),
                .returnValue(tagged),
            ])
            declarations.append(arena.appendDecl(.function(newArray)))
            let result = arena.appendExpr(.unit)
            let sumArray = makeFunction(symbol: SymbolID(rawValue: index + 1), name: "sumNarrow" + String(index),
                                        params: [parameter], body: [
                .constValue(result: raw, value: .symbolRef(parameter.symbol)),
                .call(callee: interner.intern(helper), arguments: [raw], result: result, canThrow: false),
                .returnValue(result),
            ])
            declarations.append(arena.appendDecl(.function(sumArray)))
        }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let ulongParam = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        let ulongRaw = arena.appendExpr(.symbolRef(ulongParam.symbol))
        var ulongArrayBody: [KIRInstruction] = [.constValue(result: ulongRaw, value: .symbolRef(ulongParam.symbol))]
        let ulongArray = call("kk_array_new", [ulongRaw], &ulongArrayBody)
        let ulongTag = arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.ULongArray")))
        let ulongTagged = call("kk_array_tag_type", [ulongArray, ulongTag], &ulongArrayBody)
        ulongArrayBody.append(.returnValue(ulongTagged))
        function(9, "newULongArray", [ulongParam], ulongArrayBody)
        var ulongSumBody: [KIRInstruction] = [.constValue(result: ulongRaw, value: .symbolRef(ulongParam.symbol))]
        let ulongSum = call("__kk_wasm_prim_array_sum_long", [ulongRaw], &ulongSumBody)
        ulongSumBody.append(.returnValue(ulongSum))
        function(10, "sumULongArray", [ulongParam], ulongSumBody)
        let names=["__kk_op_rangeTo","__kk_int_progression_fromClosedRange","__kk_long_rangeTo","__kk_long_progression_fromClosedRange","__kk_char_rangeTo","__kk_char_progression_fromClosedRange"]
        for (idx,name) in (names + ["__kk_uint_rangeTo", "__kk_uint_progression_fromClosedRange"]).enumerated() {
            let params=(0..<(idx%2==0 ? 2:3)).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
            let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            let range=call(name,args,&body)
            let result=call("__kk_range_sum",[range],&body)
            body.append(.returnValue(result));function(Int32(idx < 6 ? idx + 1 : idx + 5),"sum"+String(idx),params,body)
        }
        let arrayParam = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        let raw = arena.appendExpr(.symbolRef(arrayParam.symbol))
        var arrayBody: [KIRInstruction] = [.constValue(result: raw, value: .symbolRef(arrayParam.symbol))]
        let array = call("kk_array_new", [raw], &arrayBody)
        let tag = arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.UIntArray")))
        let tagged = call("kk_array_tag_type", [array, tag], &arrayBody)
        arrayBody.append(.returnValue(tagged))
        function(7, "newUIntArray", [arrayParam], arrayBody)
        var sumBody: [KIRInstruction] = [.constValue(result: raw, value: .symbolRef(arrayParam.symbol))]
        let sum = call("__kk_wasm_prim_array_sum_uint", [raw], &sumBody)
        sumBody.append(.returnValue(sum))
        function(8, "sumUIntArray", [arrayParam], sumBody)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const cases = [[0, "1", "4", "1", "10"], [0, "4", "1", "1", "0"], [0, "2147483645", "2147483647", "1", "2147483642"], [0, "-2147483648", "-2147483646", "1", "-2147483645"], [0, "2147483646", "2147483647", "1", "-3"], [0, "-2147483648", "-2147483647", "1", "1"], [0, "-3", "3", "1", "0"], [0, "1073741824", "1073741825", "1", "-2147483647"], [1, "2147483643", "2147483647", "2", "2147483639"], [1, "2147483647", "2147483643", "-2", "2147483639"], [1, "-2147483648", "-2147483644", "2", "-2147483642"], [1, "-2147483644", "-2147483648", "-2", "-2147483642"], [1, "5", "1", "2", "0"], [1, "1", "5", "-2", "0"], [1, "1", "9", "2", "25"], [1, "-9", "-1", "2", "-25"], [1, "2147483647", "2147483647", "1", "2147483647"], [1, "-2147483648", "-2147483648", "-1", "-2147483648"], [2, "1", "4", "1", "10"], [2, "4", "1", "1", "0"], [2, "2147483645", "2147483647", "1", "6442450938"], [2, "-2147483648", "-2147483646", "1", "-6442450941"], [2, "9223372036854775802", "9223372036854775804", "1", "9223372036854775793"], [2, "-9223372036854775804", "-9223372036854775802", "1", "-9223372036854775793"], [3, "2147483643", "2147483647", "2", "6442450935"], [3, "2147483647", "2147483643", "-2", "6442450935"], [3, "1", "9", "2", "25"], [3, "-9", "-1", "2", "-25"], [3, "9223372036854775800", "9223372036854775804", "2", "9223372036854775790"], [3, "-9223372036854775802", "-9223372036854775804", "-2", "10"], [4, "0", "3", "1", "6"], [4, "65533", "65535", "1", "196602"], [4, "4", "1", "1", "0"], [5, "65531", "65535", "2", "196599"], [5, "65535", "65531", "-2", "196599"], [5, "1", "9", "2", "25"], [5, "4", "1", "2", "0"], [6, "4294967294", "4294967295", "1", "4294967293"], [6, "2147483647", "2147483649", "1", "2147483648"], [6, "4294967295", "4294967295", "1", "4294967295"], [6, "4294967295", "4294967294", "1", "0"], [6, "0", "3", "1", "6"], [7, "4294967291", "4294967295", "2", "4294967287"], [7, "4294967295", "4294967291", "-2", "4294967287"], [7, "2147483648", "2147483652", "2", "2147483654"], [7, "2147483652", "2147483648", "-2", "2147483654"], [7, "5", "1", "2", "0"], [7, "1", "5", "-2", "0"], [7, "1", "9", "2", "25"], [7, "9", "1", "-2", "25"]];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const hi = 1n << 63n, max = (1n << 64n) - 1n;
        for (const values of [[], [0n], [1n, 2n], [hi - 1n, 1n], [hi],
                              [max], [max, 1n], [max, max], [0n, hi, hi]]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const array = e.newULongArray(BigInt(values.length));
            const at = Number(array), view = new DataView(e.memory.buffer);
            values.forEach((value, index) => view.setBigUint64(at + 8 * index, value, true));
            const expected = BigInt.asIntN(64, values.reduce((sum, value) => sum + value, 0n));
            const before = Array.from(new Uint8Array(e.memory.buffer, at - 16, 16 + 8 * values.length));
            assert.equal(e.sumULongArray(array), expected);
            assert.deepEqual(Array.from(new Uint8Array(e.memory.buffer, at - 16, 16 + 8 * values.length)), before);
        }
        let failures=0, controls=0;
        for(const [kind,f,l,s,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const args=[BigInt(f),BigInt(l)];
            if(kind%2)args.push(BigInt(s));
            const actual=e["sum"+kind](...args);
            if(kind>=2&&kind<6)++controls;
            if(actual!==BigInt(expected)){++failures;console.log(kind,f,l,s,String(actual),expected);}
        }
        for (const [kind, mask] of [[13, 255n], [15, 65535n]]) {
            const valuesList = [[], [0n], [1n, 2n], [mask], [-1n], [-1n, 0n, 1n],
                                [-(mask + 1n) / 2n, mask, 1n], [mask, mask, mask]];
            if (kind === 15) valuesList.push(Array(65538).fill(-1n));
            for (const values of valuesList) {
                const e = (await WebAssembly.instantiate(module)).exports;
                const array = e["newNarrow" + kind](BigInt(values.length));
                const at = Number(array), view = new DataView(e.memory.buffer);
                values.forEach((value, index) => view.setBigInt64(at + 8 * index, value, true));
                const expected = BigInt.asUintN(32, values.reduce((sum, value) => sum + (value & mask), 0n));
                const before = new Uint8Array(e.memory.buffer.slice(at - 16, at + 8 * values.length));
                assert.equal(e["sumNarrow" + kind](array), expected);
                assert.deepEqual(new Uint8Array(e.memory.buffer.slice(at - 16, at + 8 * values.length)), before);
            }
        }
        console.log(cases.length+" cases, "+failures+" mismatches, "+controls+" Long/Char controls");
        assert.equal(failures,0);
        for (const values of [[], [0n], [1n, 2n], [2147483647n, 1n],
                              [4294967295n], [4294967295n, 1n],
                              [4294967295n, 4294967295n], [0n, 4294967295n, 2n]]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const array = e.newUIntArray(BigInt(values.length));
            const at = Number(array), view = new DataView(e.memory.buffer);
            values.forEach((value, index) => view.setBigInt64(at + 8 * index, value, true));
            const expected = BigInt.asUintN(32, values.reduce((sum, value) => sum + value, 0n));
            const before = Array.from(new Uint8Array(e.memory.buffer, at - 16, 16 + 8 * values.length));
            assert.equal(e.sumUIntArray(array), expected);
            assert.deepEqual(Array.from(new Uint8Array(e.memory.buffer, at - 16, 16 + 8 * values.length)), before);
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "50 cases, 0 mismatches, 19 Long/Char controls\n")
    }

    @Test
    func runsListViewAndConcurrentModificationChecksUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func const(_ v: Int64) -> KIRExprID {
            let id = e()
            body.append(.constValue(result: id, value: .intLiteral(v)))
            return id
        }
        func slit(_ s: String) -> KIRExprID {
            let id = e()
            body.append(.constValue(
                result: id, value: .stringLiteral(interner.intern(s))
            ))
            return id
        }
        func call(_ name: String, _ args: [KIRExprID],
                  result: KIRExprID? = nil,
                  canThrow: Bool = false, thrown: KIRExprID? = nil) {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: result,
                              canThrow: canThrow, thrownResult: thrown))
        }
        let arr = e(), list = e(), iter = e(), iter2 = e()
        let view = e(), view2 = e(), got = e(), str = e()
        let cmeSlot = e(), nseeSlot = e(), viewSlot = e(), caught = e()
        let n3 = const(3), n4 = const(4), n9 = const(9)
        let n0 = const(0), n1 = const(1), n2 = const(2)
        call("kk_array_new", [n3], result: arr)
        for i in 0..<3 {
            call("kk_array_set", [arr, const(Int64(i)), const(Int64(i + 1))])
        }
        call("__kk_array_list_of", [arr, n3], result: list)
        let renderView = e(), emptyView = e(), renderError = e()
        call("kk_list_subList", [list, n0, n2], result: renderView)
        call("kk_any_to_string", [renderView, n1], result: str)
        call("__kk_println_raw", [str])
        call("kk_list_subList", [list, n1, n1], result: emptyView)
        call("kk_any_to_string", [emptyView, n1], result: str)
        call("__kk_println_raw", [str])
        call("kk_list_iterator", [list], result: iter)
        call("kk_list_iterator_next", [iter])
        call("__kk_mutable_list_add", [list, n4])
        call("__kk_any_to_string_throwing", [renderView, n1], result: str,
             canThrow: true, thrown: renderError)
        call("__kk_throwable_toString", [renderError], result: caught)
        call("__kk_println_raw", [caught])
        call("kk_list_iterator_next", [iter], result: e(),
             canThrow: true, thrown: cmeSlot)
        let cmeL: Int32 = 90, cmeDone: Int32 = 91
        body.append(.jumpIfNotNull(value: cmeSlot, target: cmeL))
        call("__kk_println_raw", [slit("miss")])
        body.append(.jump(cmeDone))
        body.append(.label(cmeL))
        call("__kk_throwable_toString", [cmeSlot], result: caught)
        call("__kk_println_raw", [caught])
        body.append(.label(cmeDone))
        call("kk_list_iterator", [list], result: iter2)
        for _ in 0..<4 { call("kk_list_iterator_next", [iter2]) }
        call("kk_list_iterator_next", [iter2], result: e(),
             canThrow: true, thrown: nseeSlot)
        let nseeL: Int32 = 92, nseeDone: Int32 = 93
        body.append(.jumpIfNotNull(value: nseeSlot, target: nseeL))
        call("__kk_println_raw", [slit("miss")])
        body.append(.jump(nseeDone))
        body.append(.label(nseeL))
        call("__kk_throwable_toString", [nseeSlot], result: caught)
        call("__kk_println_raw", [caught])
        body.append(.label(nseeDone))
        call("kk_list_subList", [list, n0, n2], result: view)
        call("__kk_list_get", [view, n0], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        call("__kk_set_size", [view], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        let freshViewIterator = e()
        call("kk_list_iterator", [view], result: freshViewIterator)
        call("kk_list_iterator_next", [freshViewIterator], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        call("__kk_mutable_list_add", [list, n9])
        // This iterator captures the new root epoch, but the source view
        // itself is stale. next must reject it before reading its window.
        let staleViewIterator = e(), staleIteratorSlot = e()
        call("kk_list_iterator", [view], result: staleViewIterator)
        call("kk_list_iterator_next", [staleViewIterator], result: e(),
             canThrow: true, thrown: staleIteratorSlot)
        let staleIteratorCatch: Int32 = 96, staleIteratorDone: Int32 = 97
        body.append(.jumpIfNotNull(value: staleIteratorSlot, target: staleIteratorCatch))
        call("__kk_println_raw", [slit("miss")])
        body.append(.jump(staleIteratorDone))
        body.append(.label(staleIteratorCatch))
        call("__kk_throwable_toString", [staleIteratorSlot], result: caught)
        call("__kk_println_raw", [caught])
        body.append(.label(staleIteratorDone))
        call("__kk_list_check_modification", [view],
             canThrow: true, thrown: viewSlot)
        let vcL: Int32 = 94, vcDone: Int32 = 95
        body.append(.jumpIfNotNull(value: viewSlot, target: vcL))
        call("__kk_println_raw", [slit("miss")])
        body.append(.jump(vcDone))
        body.append(.label(vcL))
        call("__kk_throwable_toString", [viewSlot], result: caught)
        call("__kk_println_raw", [caught])
        body.append(.label(vcDone))
        call("kk_list_subList", [list, n1, n3], result: view2)
        call("__kk_list_get", [view2, n1], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        func setCall(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = e()
            call(name, args, result: result)
            return result
        }
        func printSetInt(_ value: KIRExprID) {
            let rendered = setCall("kk_any_to_string", [value, n1])
            call("__kk_println_raw", [rendered])
        }
        let nullWord = const(Int64.min)
        let boxedMinimum = setCall("__kk_wasm_box_long_sentinel", [nullWord])
        let elements = setCall("kk_array_new", [n3])
        call("kk_array_set", [elements, n0, nullWord])
        call("kk_array_set", [elements, n1, n0])
        call("kk_array_set", [elements, n2, boxedMinimum])
        let filtered = setCall("__kk_set_of_not_null", [elements, n3])
        printSetInt(setCall("__kk_set_size", [filtered]))
        printSetInt(setCall("__kk_set_contains", [filtered, n0]))
        printSetInt(setCall("__kk_set_contains", [filtered, boxedMinimum]))
        printSetInt(setCall("__kk_set_contains", [filtered, nullWord]))
        printSetInt(setCall("__kk_set_size", [setCall("__kk_set_of_not_null_single", [elements, n1])]))
        let ordinary = setCall("__kk_set_of", [elements, n3])
        printSetInt(setCall("__kk_set_size", [ordinary]))
        printSetInt(setCall("__kk_set_contains", [ordinary, nullWord]))
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout ==
            "[1, 2]\n[]\njava.util.ConcurrentModificationException\n"
                + "java.util.ConcurrentModificationException\n"
                + "java.util.NoSuchElementException\n"
                + "1\n2\n1\njava.util.ConcurrentModificationException\n"
                + "java.util.ConcurrentModificationException\n"
                + "3\n2\n1\n1\n0\n0\n3\n1\n")
    }

    @Test
    func rangeEndExclusiveChecksElementMaximumAndThrows() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func stableTypeID(_ fqName: String) -> Int64 {
            let hash = StableFNV1a64.digest(fqName)
            let payload = Int64(bitPattern: hash) & ((Int64(1) << 55) - 1)
            return payload == 0 ? 1 : payload
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
                  thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let creators=["__kk_op_rangeTo","__kk_long_rangeTo","__kk_char_rangeTo","__kk_uint_rangeTo","__kk_ulong_rangeTo"]
        let params=(0..<2).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
        for idx in creators.indices {
            let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            let range=call(creators[idx],args,&body)
            body.append(.storeGlobal(value:int(0),symbol:lastError))
            let thrown=arena.appendExpr(.unit)
            let result=call("__kk_range_endExclusive",[range],&body,thrown:thrown)
            body.append(.storeGlobal(value:thrown,symbol:lastError))
            body.append(.returnValue(result));function(Int32(idx+1),"exclusive"+String(idx),params,body)
        }
        let error=arena.appendExpr(.unit)
        function(20,"lastError",[],[.loadGlobal(result:error,symbol:lastError),.returnValue(error)])
        function(21,"stateErrorType",[],[.returnValue(int(stableTypeID("kotlin.IllegalStateException")))])
        for (idx,name) in ["__kk_throwable_message","kk_object_type_id"].enumerated() {
            let p=params[0], arg=arena.appendExpr(.symbolRef(p.symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(p.symbol))]
            let result=call(name,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+22),"query"+String(idx),[p],body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const cases = [[0, "1", "5", ["6"]], [0, "5", "1", ["2"]], [0, "-2147483648", "-2147483648", ["-2147483647"]], [0, "2147483645", "2147483646", ["2147483647"]], [0, "2147483646", "2147483647", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [0, "2147483647", "2147483647", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [1, "1", "5", ["6"]], [1, "5", "1", ["2"]], [1, "-9223372036854775808", "-9223372036854775808", ["-9223372036854775807"]], [1, "9223372036854775805", "9223372036854775806", ["9223372036854775807"]], [1, "9223372036854775806", "9223372036854775807", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [1, "9223372036854775807", "9223372036854775807", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [2, "1", "5", ["6"]], [2, "5", "1", ["2"]], [2, "0", "0", ["1"]], [2, "65533", "65534", ["65535"]], [2, "65534", "65535", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [2, "65535", "65535", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [3, "1", "5", ["6"]], [3, "5", "1", ["2"]], [3, "0", "0", ["1"]], [3, "4294967293", "4294967294", ["4294967295"]], [3, "4294967294", "4294967295", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [3, "4294967295", "4294967295", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [4, "1", "5", ["6"]], [4, "5", "1", ["2"]], [4, "0", "0", ["1"]], [4, "-3", "-2", ["-1"]], [4, "-2", "-1", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]], [4, "-1", "-1", ["IllegalStateException", "Cannot return the exclusive upper bound of a range that includes MAX_VALUE."]]];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function read(e,p) {
            const v=new DataView(e.memory.buffer), ptr=Number(p);
            const data=Number(v.getBigInt64(ptr,true)), len=Number(v.getBigInt64(ptr+16,true));
            return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,data,len));
        }
        let failures=0, expectedThrows=0, actualThrows=0;
        for(const [kind,f,l,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const result=e["exclusive"+kind](BigInt(f),BigInt(l));
            const err=e.lastError();
            let actual;
            if(expected[0]==="IllegalStateException") {
                ++expectedThrows;
                if(err===0n)actual=["NO ERROR",String(result)];
                else {
                    ++actualThrows;
                    const type=e.query1(err);
                    actual=[type===e.stateErrorType()?"IllegalStateException":"WRONG TYPE",read(e,e.query0(err))];
                }
            } else actual=err!==0n?["UNEXPECTED ERROR"]:[String(result)];
            if(actual.join("|")!==expected.join("|")) {++failures;console.log(kind,f,l,actual,expected);}
        }
        console.log(cases.length+" cases, "+failures+" mismatches, "+actualThrows+"/"+expectedThrows+" expected exceptions");
        assert.equal(failures,0);assert.equal(actualThrows,expectedThrows);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "30 cases, 0 mismatches, 10/10 expected exceptions\n")
    }

    @Test
    func growsItableIfaceMapPastInitialCapacityUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func const(_ v: Int64) -> KIRExprID {
            let id = e()
            body.append(.constValue(result: id, value: .intLiteral(v)))
            return id
        }
        func call(_ name: String, _ args: [KIRExprID], result: KIRExprID? = nil) {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: result,
                              canThrow: false, thrownResult: nil))
        }
        let obj = e(), got = e(), str = e()
        call("kk_object_new", [const(4), const(4242)], result: obj)
        for i in 0..<Int64(10) {
            call("kk_object_register_itable_iface", [obj, const(5000 + i), const(i)])
            call("kk_object_register_itable_method", [obj, const(i), const(0), const(700 + i)])
        }
        call("__kk_wasm_itable_lookup", [obj, const(5000), const(0)], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        call("__kk_wasm_itable_lookup", [obj, const(5009), const(0)], result: got)
        call("kk_any_to_string", [got], result: str)
        call("__kk_println_raw", [str])
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "700\n709\n")
    }

    @Test
    func kParameterTypeKeepsTheReflectedValueAndTheLegacyFallbackSeparate() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func text(_ value: String) -> KIRExprID { arena.appendExpr(.stringLiteral(interner.intern(value))) }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func report(_ value: KIRExprID) {
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [value, int(1)])))
        }
        func equal(_ a: KIRExprID, _ b: KIRExprID) {
            report(call("kk_op_eq", [a, b]))
        }
        func parameter(_ legacy: KIRExprID, owner: Int64) -> KIRExprID {
            call("__kk_kparameter_create_typed", [int(0), text("argument"), legacy, int(3), int(3), int(5), int(owner)])
        }
        func get(_ parameter: KIRExprID) -> KIRExprID { call("__kk_kparameter_get_type", [parameter]) }
        let legacy = int(42)
        let first = parameter(legacy, owner: 1)
        let otherLegacy = int(84)
        let second = parameter(otherLegacy, owner: 2)
        let classifier = call("__kk_kclass_create", [int(5), text("kotlin.Int")])
        let base = call("__kk_ktype_create", [classifier, int(0), int(0)])
        let nullable = call("__kk_ktype_with_nullability", [base, int(1)])
        equal(get(first), legacy)
        report(call("__kk_kparameter_set_type", [first, base]))
        equal(get(first), base)
        _ = call("__kk_kparameter_set_array_component", [first, nullable])
        equal(get(first), base)
        equal(get(second), otherLegacy)
        _ = call("__kk_kparameter_set_type", [first, nullable])
        equal(get(first), nullable)
        _ = call("__kk_kparameter_set_type", [first, int(0)])
        equal(get(first), legacy)
        report(call("__kk_kparameter_set_type", [classifier, base]))
        equal(get(classifier), arena.appendExpr(.null))
        let display = call("__kk_string_concat_flat", [text("display"), text(" fallback")])
        let legacyStringParameter = parameter(display, owner: 3)
        body.append(println(interner.intern("__kk_println_raw"), get(legacyStringParameter)))
        body.append(.returnUnit)

        let main = arena.appendDecl(.function(makeFunction(symbol: entry, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [main])], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: entry,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let result = try runUnderNode(wasm.bytes)
        let output = try #require(result)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == String(repeating: "1\n", count: 9) + "display fallback\n")
    }

    @Test
    func dispatchesRegisteredAnyOverridesUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let toStrSymbol = SymbolID(rawValue: 2)
        let eqSymbol = SymbolID(rawValue: 3)
        let throwingHashSymbol = SymbolID(rawValue: 4)
        let laterHashSymbol = SymbolID(rawValue: 5)
        let forwardingHashSymbol = SymbolID(rawValue: 6)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var toStrBody: [KIRInstruction] = []
        let s = e()
        toStrBody.append(.constValue(result: s, value: .stringLiteral(interner.intern("OVR"))))
        toStrBody.append(.returnValue(s))
        var eqBody: [KIRInstruction] = []
        let one = e()
        eqBody.append(.constValue(result: one, value: .intLiteral(1)))
        eqBody.append(.returnValue(one))
        let hashReceiver = KIRParameter(symbol: SymbolID(rawValue: 13), type: TypeID(rawValue: 0))
        let receiver = e(.symbolRef(hashReceiver.symbol))
        let firstMessage = e()
        let firstHashBody: [KIRInstruction] = [
            .constValue(result: firstMessage, value: .stringLiteral(interner.intern("hash first"))),
            .call(callee: interner.intern("__kk_println_raw"), arguments: [firstMessage],
                  result: nil, canThrow: false),
            .rethrow(value: receiver),
        ]
        let laterMessage = e(), laterResult = e()
        let laterHashBody: [KIRInstruction] = [
            .constValue(result: laterMessage, value: .stringLiteral(interner.intern("hash later"))),
            .call(callee: interner.intern("__kk_println_raw"), arguments: [laterMessage],
                  result: nil, canThrow: false),
            .constValue(result: laterResult, value: .intLiteral(11)),
            .returnValue(laterResult),
        ]
        let forwardingHashBody: [KIRInstruction] = [
            .call(callee: interner.intern("kk_any_hashCode"), arguments: [receiver, e(.intLiteral(0))],
                  result: nil, canThrow: false),
            .returnValue(e(.intLiteral(11))),
        ]
        var body: [KIRInstruction] = []
        func const(_ v: Int64) -> KIRExprID {
            let id = e()
            body.append(.constValue(result: id, value: .intLiteral(v)))
            return id
        }
        func call(_ name: String, _ args: [KIRExprID], result: KIRExprID? = nil, thrown: KIRExprID? = nil) {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
        }
        let obj = e(), str = e(), eqRes = e()
        let toStrRef = e(), eqRef = e()
        call("kk_object_new", [const(4), const(4242)], result: obj)
        body.append(.constValue(result: toStrRef, value: .symbolRef(toStrSymbol)))
        body.append(.constValue(result: eqRef, value: .symbolRef(eqSymbol)))
        call("kk_object_register_any_to_string", [obj, toStrRef])
        call("kk_object_register_equals_override", [obj, eqRef])
        call("kk_any_to_string", [obj], result: str)
        call("__kk_println_raw", [str])
        call("kk_any_member_equals", [obj, const(7)], result: eqRes)
        call("kk_any_to_string", [eqRes], result: str)
        call("__kk_println_raw", [str])

        let first = e(), later = e()
        call("__kk_illegal_state_exception_new", [], result: first)
        call("kk_object_new", [const(4), const(4242)], result: later)
        call("kk_object_register_hashcode_override", [first, e(.symbolRef(throwingHashSymbol))])
        call("kk_object_register_hashcode_override", [later, e(.symbolRef(laterHashSymbol))])
        func array(_ elements: [KIRExprID]) -> KIRExprID {
            let result = e()
            call("kk_array_new", [const(Int64(elements.count))], result: result)
            for (index, element) in elements.enumerated() {
                call("kk_array_set", [result, const(Int64(index)), element])
            }
            return result
        }
        func checkHash(_ callee: String, _ arguments: [KIRExprID], canThrow: Bool) {
            let result = e(), thrown = e(), same = e(), text = e()
            body.append(.call(callee: interner.intern(callee), arguments: arguments,
                              result: result, canThrow: canThrow, thrownResult: thrown))
            call("kk_op_eq", [thrown, first], result: same)
            call("kk_any_to_string", [same], result: text)
            call("__kk_println_raw", [text])
            call("kk_op_eq", [result, const(0)], result: same)
            call("kk_any_to_string", [same], result: text)
            call("__kk_println_raw", [text])
        }
        let wrapped = e()
        call("kk_runtime_result_success", [first], result: wrapped)
        checkHash("kk_any_hashCode", [wrapped, const(0)], canThrow: false)
        checkHash("kk_any_member_hashCode", [first], canThrow: false)
        checkHash("forwardingHash", [first], canThrow: true)
        for factory in ["__kk_list_of", "__kk_set_of"] {
            let collection = e()
            call(factory, [array([first, later]), const(2)], result: collection)
            checkHash("__kk_wasm_collection_hash", [collection], canThrow: true)
        }
        for (key, value) in [(first, later), (later, first)] {
            let map = e()
            call("__kk_map_of", [array([key]), array([value]), const(1)], result: map)
            checkHash("__kk_wasm_collection_hash", [map], canThrow: true)
        }
        body.append(.returnUnit)
        let decls = [
            arena.appendDecl(.function(
                makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
            )),
            arena.appendDecl(.function(
                makeFunction(
                    symbol: toStrSymbol, name: "objToString",
                    params: [KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))],
                    body: toStrBody
                )
            )),
            arena.appendDecl(.function(
                makeFunction(
                    symbol: eqSymbol, name: "objEquals",
                    params: [
                        KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0)),
                        KIRParameter(symbol: SymbolID(rawValue: 12), type: TypeID(rawValue: 0)),
                    ],
                    body: eqBody
                )
            )),
            arena.appendDecl(.function(makeFunction(
                symbol: throwingHashSymbol, name: "hashFirst", params: [hashReceiver], body: firstHashBody
            ))),
            arena.appendDecl(.function(makeFunction(
                symbol: laterHashSymbol, name: "hashLater", params: [hashReceiver], body: laterHashBody
            ))),
            arena.appendDecl(.function(makeFunction(
                symbol: forwardingHashSymbol, name: "forwardingHash", params: [hashReceiver], body: forwardingHashBody
            ))),
        ]
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: decls)],
            arena: arena
        )
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "OVR\n1\n" + String(repeating: "hash first\n1\n1\n", count: 6) +
                "hash later\nhash first\n1\n1\n")
    }

    @Test
    func checkedAnyStringRenderingPreservesOverrideAndTypedFailureUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let successful = SymbolID(rawValue: 2)
        let throwing = SymbolID(rawValue: 3)
        let nullable = SymbolID(rawValue: 4)
        let throwingSelf = SymbolID(rawValue: 5)
        let printlnRaw = interner.intern("__kk_println_raw")
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func str(_ value: String) -> KIRExprID { arena.appendExpr(.stringLiteral(interner.intern(value))) }
        func call(
            _ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil, into body: inout [KIRInstruction]
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func override(_ id: SymbolID, body: [KIRInstruction]) -> KIRDeclID {
            arena.appendDecl(.function(makeFunction(
                symbol: id, name: "renderOverride\(id.rawValue)",
                params: [KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))], body: body
            )))
        }

        let null = arena.appendExpr(.null)
        let overriding = override(successful, body: [println(printlnRaw, str("called once")), .returnValue(str("shown"))])
        var failure: [KIRInstruction] = [println(printlnRaw, str("throw called once"))]
        let throwable = call("__kk_illegal_argument_exception_new_message", [str("checked")], into: &failure)
        failure.append(.rethrow(value: throwable))
        let rejecting = override(throwing, body: failure)
        let returnsNull = override(nullable, body: [.returnValue(null)])
        let selfRejecting = override(throwingSelf, body: [
            println(printlnRaw, str("join render throws")),
            .rethrow(value: arena.appendExpr(.symbolRef(SymbolID(rawValue: 10)))),
        ])

        var body: [KIRInstruction] = []
        func receiver(_ method: SymbolID) -> KIRExprID {
            let object = call("kk_object_new", [int(0), int(42)], into: &body)
            let function = arena.appendExpr(.symbolRef(method))
            _ = call("kk_object_register_any_to_string", [object, function], into: &body)
            return object
        }
        func render(_ value: KIRExprID, tag: Int64 = 1) -> KIRExprID {
            let thrown = arena.appendExpr(.unit)
            let result = call("__kk_any_to_string_throwing", [value, int(tag)], thrown: thrown, into: &body)
            body.append(println(printlnRaw, result))
            return thrown
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)], into: &body)))
        }

        printInt(call("kk_op_eq", [render(receiver(successful)), int(0)], into: &body))
        let thrown = render(receiver(throwing))
        let expectedType = WasmRuntimeHelpers.stableNominalTypeID("kotlin.IllegalArgumentException")
        let token = int(Int64(bitPattern: UInt64(expectedType) << 9 | 6))
        printInt(call("kk_op_is", [thrown, token], into: &body))
        _ = render(receiver(nullable))
        _ = render(null)
        _ = render(str("plain"))
        _ = render(int(-42))
        _ = render(int(1), tag: 2)
        let boxed = call("kk_box_double_nonnull", [arena.appendExpr(.doubleLiteral(3.5))], into: &body)
        _ = render(boxed)
        printInt(call("kk_op_eq", [render(str("after catch")), int(0)], into: &body))
        let first = call("__kk_illegal_argument_exception_new_message", [str("join")], into: &body)
        let later = receiver(successful)
        let elements = call("kk_array_new", [int(2)], into: &body)
        _ = call("kk_array_set", [elements, int(0), first], into: &body)
        _ = call("kk_array_set", [elements, int(1), later], into: &body)
        let list = call("__kk_list_of", [elements, int(2)], into: &body)
        _ = call("kk_object_register_any_to_string", [
            first, arena.appendExpr(.symbolRef(throwingSelf)),
        ], into: &body)
        let joinThrown = arena.appendExpr(.unit)
        let joined = call("__kk_string_joinToString", [list, str("|"), str("["), str("]")],
                          thrown: joinThrown, into: &body)
        printInt(call("kk_op_eq", [joinThrown, first], into: &body))
        printInt(call("kk_op_eq", [joined, int(0)], into: &body))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry, overriding, rejecting, returnsNull, selfRejecting])], arena: arena
        )
        let wasm = try emit(module, entry: main)
        #expect(!String(decoding: wasm, as: UTF8.self).contains("$stub___kk_any_to_string_throwing"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "called once", "shown", "1", "throw called once", "", "1",
            "null", "null", "plain", "-42", "true", "3.5", "after catch", "1",
            "join render throws", "1", "1", "",
        ].joined(separator: "\n"))
    }

    @Test
    func wasmCodePointCountCountsOnlyPairsInsideCheckedUTF16Span() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func stableTypeID(_ fqName: String) -> Int64 {
            let hash = StableFNV1a64.digest(fqName)
            let payload = Int64(bitPattern: hash) & ((Int64(1) << 55) - 1)
            return payload == 0 ? 1 : payload
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
                  thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
        }
        let methods=["__kk_string_codePointCount","__kk_string_codePointCount_from","__kk_string_codePointCount_range"]
        for idx in methods.indices {
            let params=(0..<(idx+1)).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
            let args=params.map{arena.appendExpr(.symbolRef($0.symbol))}
            var body:[KIRInstruction]=zip(args,params).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
            body.append(.storeGlobal(value:int(0),symbol:lastError))
            let thrown=arena.appendExpr(.unit)
            let result=call(methods[idx],args,&body,thrown:thrown)
            body.append(.storeGlobal(value:thrown,symbol:lastError))
            body.append(.returnValue(result));function(Int32(idx+1),"count"+String(idx),params,body)
        }
        let error=arena.appendExpr(.unit)
        function(20,"lastError",[],[.loadGlobal(result:error,symbol:lastError),.returnValue(error)])
        function(21,"indexErrorType",[],[.returnValue(int(stableTypeID("kotlin.IndexOutOfBoundsException")))])
        let unary=KIRParameter(symbol:SymbolID(rawValue:100),type:type)
        for (idx,name) in ["__kk_throwable_message","kk_object_type_id","__kk_wasm_char_to_string"].enumerated() {
            let arg=arena.appendExpr(.symbolRef(unary.symbol))
            var body:[KIRInstruction]=[.constValue(result:arg,value:.symbolRef(unary.symbol))]
            let result=call(name,[arg],&body)
            body.append(.returnValue(result));function(Int32(idx+22),"query"+String(idx),[unary],body)
        }
        let binary=(0..<2).map{KIRParameter(symbol:SymbolID(rawValue:Int32(100+$0)),type:type)}
        let args=binary.map{arena.appendExpr(.symbolRef($0.symbol))}
        var appendBody:[KIRInstruction]=zip(args,binary).map{.constValue(result:$0.0,value:.symbolRef($0.1.symbol))}
        let concat=call("__kk_string_concat_flat",args,&appendBody);appendBody.append(.returnValue(concat))
        function(26,"concat",binary,appendBody)
        let literal=KIRExprKind.stringLiteral(interner.intern(""))
        let value=arena.appendExpr(literal)
        function(27,"empty",[],[.constValue(result:value,value:literal),.returnValue(value)])
        var renderBody: [KIRInstruction] = zip(args, binary).map {
            .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
        }
        let rendered = call("kk_any_to_string", args, &renderBody)
        renderBody.append(.returnValue(rendered))
        function(28, "renderTypedWord", binary, renderBody)
        for (index, name) in ["kk_box_long_nonnull", "kk_box_ulong_nonnull"].enumerated() {
            var body: [KIRInstruction] = []
            let box = call(name, [int(Int64.min)], &body)
            body.append(.returnValue(box))
            function(Int32(index + 29), "sentinelBox" + String(index), [], body)
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from 'node:fs';
        const texts = [[], [65, 66, 67], [233, 0, 12288], [55357, 56832], [65, 55357, 56832, 66], [55296], [57343], [55296, 65, 57343], [55296, 55296, 56320, 56320], [55357, 56832, 55357, 56832, 233]];
        // Stock Kotlin 2.4.20 Java String codePointCount: every valid UTF-16
        // subspan and representative invalid bounds. Native message detail
        // is checked separately for the project's checked ABI.
        const cases = [
            [0, 0, 0, 0, "0"], [0, 1, 0, 0, "0"], [0, 2, 0, 0, "0"], [0, 1, -1, 0, "IndexOutOfBoundsException"], [0, 1, 1, 0, "IndexOutOfBoundsException"], [0, 2, -1, 0, "IndexOutOfBoundsException"], [0, 2, 0, 1, "IndexOutOfBoundsException"], [0, 2, 1, 0, "IndexOutOfBoundsException"], [0, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [1, 0, 0, 3, "3"], [1, 1, 0, 3, "3"], [1, 1, 1, 3, "2"], [1, 1, 2, 3, "1"], [1, 1, 3, 3, "0"], [1, 2, 0, 0, "0"], [1, 2, 0, 1, "1"], [1, 2, 0, 2, "2"], [1, 2, 0, 3, "3"], [1, 2, 1, 1, "0"], [1, 2, 1, 2, "1"], [1, 2, 1, 3, "2"], [1, 2, 2, 2, "0"], [1, 2, 2, 3, "1"], [1, 2, 3, 3, "0"], [1, 1, -1, 3, "IndexOutOfBoundsException"], [1, 1, 4, 3, "IndexOutOfBoundsException"], [1, 2, -1, 0, "IndexOutOfBoundsException"], [1, 2, 0, 4, "IndexOutOfBoundsException"], [1, 2, 1, 0, "IndexOutOfBoundsException"], [1, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [2, 0, 0, 3, "3"], [2, 1, 0, 3, "3"], [2, 1, 1, 3, "2"], [2, 1, 2, 3, "1"], [2, 1, 3, 3, "0"], [2, 2, 0, 0, "0"], [2, 2, 0, 1, "1"], [2, 2, 0, 2, "2"], [2, 2, 0, 3, "3"], [2, 2, 1, 1, "0"], [2, 2, 1, 2, "1"], [2, 2, 1, 3, "2"], [2, 2, 2, 2, "0"], [2, 2, 2, 3, "1"], [2, 2, 3, 3, "0"], [2, 1, -1, 3, "IndexOutOfBoundsException"], [2, 1, 4, 3, "IndexOutOfBoundsException"], [2, 2, -1, 0, "IndexOutOfBoundsException"], [2, 2, 0, 4, "IndexOutOfBoundsException"], [2, 2, 1, 0, "IndexOutOfBoundsException"], [2, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [3, 0, 0, 2, "1"], [3, 1, 0, 2, "1"], [3, 1, 1, 2, "1"], [3, 1, 2, 2, "0"], [3, 2, 0, 0, "0"], [3, 2, 0, 1, "1"], [3, 2, 0, 2, "1"], [3, 2, 1, 1, "0"], [3, 2, 1, 2, "1"], [3, 2, 2, 2, "0"], [3, 1, -1, 2, "IndexOutOfBoundsException"], [3, 1, 3, 2, "IndexOutOfBoundsException"], [3, 2, -1, 0, "IndexOutOfBoundsException"], [3, 2, 0, 3, "IndexOutOfBoundsException"], [3, 2, 1, 0, "IndexOutOfBoundsException"], [3, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [4, 0, 0, 4, "3"], [4, 1, 0, 4, "3"], [4, 1, 1, 4, "2"], [4, 1, 2, 4, "2"], [4, 1, 3, 4, "1"], [4, 1, 4, 4, "0"], [4, 2, 0, 0, "0"], [4, 2, 0, 1, "1"], [4, 2, 0, 2, "2"], [4, 2, 0, 3, "2"], [4, 2, 0, 4, "3"], [4, 2, 1, 1, "0"], [4, 2, 1, 2, "1"], [4, 2, 1, 3, "1"], [4, 2, 1, 4, "2"], [4, 2, 2, 2, "0"], [4, 2, 2, 3, "1"], [4, 2, 2, 4, "2"], [4, 2, 3, 3, "0"], [4, 2, 3, 4, "1"], [4, 2, 4, 4, "0"], [4, 1, -1, 4, "IndexOutOfBoundsException"], [4, 1, 5, 4, "IndexOutOfBoundsException"], [4, 2, -1, 0, "IndexOutOfBoundsException"], [4, 2, 0, 5, "IndexOutOfBoundsException"], [4, 2, 1, 0, "IndexOutOfBoundsException"], [4, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [5, 0, 0, 1, "1"], [5, 1, 0, 1, "1"], [5, 1, 1, 1, "0"], [5, 2, 0, 0, "0"], [5, 2, 0, 1, "1"], [5, 2, 1, 1, "0"], [5, 1, -1, 1, "IndexOutOfBoundsException"], [5, 1, 2, 1, "IndexOutOfBoundsException"], [5, 2, -1, 0, "IndexOutOfBoundsException"], [5, 2, 0, 2, "IndexOutOfBoundsException"], [5, 2, 1, 0, "IndexOutOfBoundsException"], [5, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [6, 0, 0, 1, "1"], [6, 1, 0, 1, "1"], [6, 1, 1, 1, "0"], [6, 2, 0, 0, "0"], [6, 2, 0, 1, "1"], [6, 2, 1, 1, "0"], [6, 1, -1, 1, "IndexOutOfBoundsException"], [6, 1, 2, 1, "IndexOutOfBoundsException"], [6, 2, -1, 0, "IndexOutOfBoundsException"], [6, 2, 0, 2, "IndexOutOfBoundsException"], [6, 2, 1, 0, "IndexOutOfBoundsException"], [6, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [7, 0, 0, 3, "3"], [7, 1, 0, 3, "3"], [7, 1, 1, 3, "2"], [7, 1, 2, 3, "1"], [7, 1, 3, 3, "0"], [7, 2, 0, 0, "0"], [7, 2, 0, 1, "1"], [7, 2, 0, 2, "2"], [7, 2, 0, 3, "3"], [7, 2, 1, 1, "0"], [7, 2, 1, 2, "1"], [7, 2, 1, 3, "2"], [7, 2, 2, 2, "0"], [7, 2, 2, 3, "1"], [7, 2, 3, 3, "0"], [7, 1, -1, 3, "IndexOutOfBoundsException"], [7, 1, 4, 3, "IndexOutOfBoundsException"], [7, 2, -1, 0, "IndexOutOfBoundsException"], [7, 2, 0, 4, "IndexOutOfBoundsException"], [7, 2, 1, 0, "IndexOutOfBoundsException"], [7, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [8, 0, 0, 4, "3"], [8, 1, 0, 4, "3"], [8, 1, 1, 4, "2"], [8, 1, 2, 4, "2"], [8, 1, 3, 4, "1"], [8, 1, 4, 4, "0"], [8, 2, 0, 0, "0"], [8, 2, 0, 1, "1"], [8, 2, 0, 2, "2"], [8, 2, 0, 3, "2"], [8, 2, 0, 4, "3"], [8, 2, 1, 1, "0"], [8, 2, 1, 2, "1"], [8, 2, 1, 3, "1"], [8, 2, 1, 4, "2"], [8, 2, 2, 2, "0"], [8, 2, 2, 3, "1"], [8, 2, 2, 4, "2"], [8, 2, 3, 3, "0"], [8, 2, 3, 4, "1"], [8, 2, 4, 4, "0"], [8, 1, -1, 4, "IndexOutOfBoundsException"], [8, 1, 5, 4, "IndexOutOfBoundsException"], [8, 2, -1, 0, "IndexOutOfBoundsException"], [8, 2, 0, 5, "IndexOutOfBoundsException"], [8, 2, 1, 0, "IndexOutOfBoundsException"], [8, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"],
            [9, 0, 0, 5, "3"], [9, 1, 0, 5, "3"], [9, 1, 1, 5, "3"], [9, 1, 2, 5, "2"], [9, 1, 3, 5, "2"], [9, 1, 4, 5, "1"], [9, 1, 5, 5, "0"], [9, 2, 0, 0, "0"], [9, 2, 0, 1, "1"], [9, 2, 0, 2, "1"], [9, 2, 0, 3, "2"], [9, 2, 0, 4, "2"], [9, 2, 0, 5, "3"], [9, 2, 1, 1, "0"], [9, 2, 1, 2, "1"], [9, 2, 1, 3, "2"], [9, 2, 1, 4, "2"], [9, 2, 1, 5, "3"], [9, 2, 2, 2, "0"], [9, 2, 2, 3, "1"], [9, 2, 2, 4, "1"], [9, 2, 2, 5, "2"], [9, 2, 3, 3, "0"], [9, 2, 3, 4, "1"], [9, 2, 3, 5, "2"], [9, 2, 4, 4, "0"], [9, 2, 4, 5, "1"], [9, 2, 5, 5, "0"], [9, 1, -1, 5, "IndexOutOfBoundsException"], [9, 1, 6, 5, "IndexOutOfBoundsException"], [9, 2, -1, 0, "IndexOutOfBoundsException"], [9, 2, 0, 6, "IndexOutOfBoundsException"], [9, 2, 1, 0, "IndexOutOfBoundsException"], [9, 2, -2147483648, 2147483647, "IndexOutOfBoundsException"]
        ];
        const module=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        function make(e, units) {
            let v=e.empty();
            for(const c of units)v=e.concat(v,e.query2(BigInt(c)));
            return v;
        }
        function read(e,p) {
            const v=new DataView(e.memory.buffer), ptr=Number(p);
            const data=Number(v.getBigInt64(ptr,true)), len=Number(v.getBigInt64(ptr+16,true));
            return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,data,len));
        }
        // Use real heap words, not guessed addresses, as typed raw payloads.
        const typed = (await WebAssembly.instantiate(module)).exports;
        const live = typed.query2(65n);
        const longBox = typed.sentinelBox0(), ulongBox = typed.sentinelBox1();
        for (const word of [live, longBox, ulongBox]) {
            assert(word > 0n && word <= 32767n && (word & 7n) === 0n,
                   "raw narrow collision fixture must fit a positive Short");
            const at = Number(word);
            const before = Array.from(new Uint8Array(typed.memory.buffer, at - 16, 40));
            for (const tag of [11n,13n]) {
                assert.equal(read(typed, typed.renderTypedWord(word, tag)), String(word));
            }
            assert.equal(read(typed, typed.renderTypedWord(word, 4n)), String.fromCharCode(at));
            assert.deepEqual(Array.from(new Uint8Array(typed.memory.buffer, at - 16, 40)), before);
        }
        assert.equal(read(typed, typed.renderTypedWord(live, 1n)), "A");
        assert.equal(read(typed, typed.renderTypedWord(longBox, 1n)), "-9223372036854775808");
        assert.equal(read(typed, typed.renderTypedWord(ulongBox, 1n)), "9223372036854775808");
        for (const [word, tag, expected] of [
            [-32768n,13n,"-32768"], [0n,13n,"0"], [65535n,11n,"65535"],
            [0n,11n,"0"], [65n,4n,"A"], [0n,4n,String.fromCharCode(0)],
            [-9223372036854775808n,13n,"null"],[-9223372036854775808n,11n,"null"],
        ]) assert.equal(read(typed, typed.renderTypedWord(word, tag)), expected);
        let failures=0, errors=0, actualErrors=0;
        for(const [t,mode,start,end,expected] of cases) {
            const e=(await WebAssembly.instantiate(module)).exports;
            const input=make(e,texts[t]), args=[input];
            if(mode>=1)args.push(BigInt(start));
            if(mode>=2)args.push(BigInt(end));
            const result=e["count"+mode](...args);
            const err=e.lastError();
            if(expected==="IndexOutOfBoundsException") {
                ++errors;
                if(err===0n){++failures;console.log(t,mode,start,end,"no exception");}
                else {
                    ++actualErrors;
                    const nativeMessage="startIndex="+start+", endIndex="+end+", length="+texts[t].length;
                    if(e.query1(err)!==e.indexErrorType()||read(e,e.query0(err))!==nativeMessage){++failures;console.log(t,mode,start,end,"bad type/message",read(e,e.query0(err)),nativeMessage);}
                }
            } else if(err!==0n||result!==BigInt(expected)){++failures;console.log(t,mode,start,end,String(result),expected);}
        }
        console.log(cases.length+" cases, "+failures+" mismatches, "+actualErrors+"/"+errors+" expected bounds exceptions");
        assert.equal(failures,0);assert.equal(actualErrors,errors);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "200 cases, 0 mismatches, 60/60 expected bounds exceptions\n")
    }

    @Test
    func runsCharSequenceItableAndWidePrimitiveIsUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        let str = e(), len = e(), idx = e(), ch = e()
        let isChar = e(), isLong = e()
        let csID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.CharSequence")
        var body: [KIRInstruction] = []
        func const(_ v: Int64) -> KIRExprID {
            let id = e()
            body.append(.constValue(result: id, value: .intLiteral(v)))
            return id
        }
        func call(_ name: String, _ args: [KIRExprID], result: KIRExprID? = nil) {
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: args, result: result,
                              canThrow: false, thrownResult: nil))
        }
        func printRaw(_ arg: KIRExprID) {
            call("__kk_println_raw", [arg])
        }
        func printViaToString(_ arg: KIRExprID) {
            let s = e()
            call("kk_any_to_string", [arg], result: s)
            printRaw(s)
        }
        body.append(.constValue(result: str, value: .stringLiteral(interner.intern("BC|AD"))))
        // CharSequence.length (itable slot 2) on a flat String → 5.
        body.append(.virtualCall(
            symbol: nil, callee: interner.intern("length"),
            receiver: str, arguments: [], result: len,
            canThrow: false, thrownResult: nil,
            dispatch: .itableDynamic(interfaceTypeID: csID, methodSlot: 2)
        ))
        printViaToString(len)
        // CharSequence.get (itable slot 0) → 'C' = 67.
        body.append(.constValue(result: idx, value: .intLiteral(1)))
        body.append(.virtualCall(
            symbol: nil, callee: interner.intern("get"),
            receiver: str, arguments: [idx], result: ch,
            canThrow: false, thrownResult: nil,
            dispatch: .itableDynamic(interfaceTypeID: csID, methodSlot: 0)
        ))
        printViaToString(ch)
        call("kk_op_is", [const(67), const(14 | 0x100)], result: isChar)
        printViaToString(isChar)
        call("kk_op_is", [const(5), const(11)], result: isLong)
        printViaToString(isLong)
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [arena.appendDecl(.function(main))])],
            arena: arena
        )
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0)
        #expect(run?.stdout == "5\n67\n1\n1\n")
    }
}
