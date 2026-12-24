@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {

    @Test
    func joinToStringStopsAtFirstExceptionFromUserCode() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        let stage = SymbolID(rawValue: 30)
        let iterator = SymbolID(rawValue: 31)
        let firstError = SymbolID(rawValue: 32)
        let lastError = SymbolID(rawValue: 33)
        let renderObject = SymbolID(rawValue: 34)
        // Iterator factory, hasNext, next, transform, rendering.
        let counts = (0..<5).map { SymbolID(rawValue: Int32(40 + $0)) }
        var declarations = ([stage, iterator, firstError, lastError, renderObject] + counts).map {
            arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func str(_ value: String) -> KIRExprID { arena.appendExpr(.stringLiteral(interner.intern(value))) }
        func call(
            _ name: String, _ arguments: [KIRExprID], _ body: inout [KIRInstruction],
            thrown: KIRExprID? = nil
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments,
                              result: result, canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let parameter = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        func callback(_ index: Int, _ name: String, _ success: (inout [KIRInstruction]) -> Void) {
            var body: [KIRInstruction] = []
            let previous = arena.appendExpr(.unit)
            let currentStage = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previous, symbol: counts[index]))
            let next = call("kk_op_add", [previous, int(1)], &body)
            body.append(.storeGlobal(value: next, symbol: counts[index]))
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index + 1)), target: 10))
            success(&body)
            body.append(.label(10))
            let error = call("__kk_illegal_state_exception_new", [], &body)
            body.append(.jumpIfEqual(lhs: next, rhs: int(1), target: 11))
            body.append(.rethrow(value: error))
            body.append(.label(11))
            body.append(.storeGlobal(value: error, symbol: firstError))
            body.append(.rethrow(value: error))
            function(Int32(index + 1), name, [parameter], body)
        }
        callback(0, "createIterator") { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: iterator))
            body.append(.returnValue(value))
        }
        callback(1, "hasNext") { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: counts[2]))
            let has = call("kk_op_lt", [value, int(3)], &body)
            body.append(.returnValue(has))
        }
        callback(2, "next") { body in
            let currentStage = arena.appendExpr(.unit)
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(5), target: 20))
            body.append(.returnValue(int(7)))
            body.append(.label(20))
            body.append(.loadGlobal(result: value, symbol: renderObject))
            body.append(.returnValue(value))
        }
        callback(3, "transform") { body in body.append(.returnValue(str("ok"))) }
        callback(4, "render") { body in body.append(.returnValue(str("rendered"))) }

        let stageParam = SymbolID(rawValue: 101)
        let stageExpr = arena.appendExpr(.symbolRef(stageParam))
        var body: [KIRInstruction] = [
            .constValue(result: stageExpr, value: .symbolRef(stageParam)),
            .storeGlobal(value: stageExpr, symbol: stage),
        ]
        for global in counts + [firstError, lastError] {
            body.append(.storeGlobal(value: int(0), symbol: global))
        }
        func object(_ name: String) -> KIRExprID {
            call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID(name))], &body)
        }
        let source = object("test.Iterable")
        let iteratorObject = object("test.Iterator")
        body.append(.storeGlobal(value: iteratorObject, symbol: iterator))
        let render = object("test.Element")
        _ = call("kk_object_register_any_to_string",
                 [render, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &body)
        body.append(.storeGlobal(value: render, symbol: renderObject))
        func register(_ value: KIRExprID, _ name: String, _ methods: [(Int64, Int32)]) {
            _ = call("kk_object_register_itable_iface",
                     [value, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0)], &body)
            for (slot, id) in methods {
                _ = call("kk_object_register_itable_method",
                         [value, int(0), int(slot), arena.appendExpr(.symbolRef(SymbolID(rawValue: id)))], &body)
            }
        }
        register(source, "kotlin.collections.Iterable", [(0, 1)])
        register(iteratorObject, "kotlin.collections.Iterator", [(0, 2), (1, 3)])
        // Stage 5 exercises the ordinary toString path with no transform.
        let transform = arena.appendExpr(.unit)
        body.append(.constValue(result: transform, value: .symbolRef(SymbolID(rawValue: 4))))
        body.append(.jumpIfEqual(lhs: stageExpr, rhs: int(5), target: 50))
        body.append(.jump(51))
        body.append(.label(50))
        body.append(.constValue(result: transform, value: .intLiteral(0)))
        body.append(.label(51))
        let thrown = arena.appendExpr(.unit)
        let result = call("__kk_wasm_join_to_string_full",
                          [source, str(","), str("["), str("]"), int(-1), str("..."), transform],
                          &body, thrown: thrown)
        body.append(.storeGlobal(value: thrown, symbol: lastError))
        body.append(.returnValue(result))
        function(6, "join", [KIRParameter(symbol: stageParam, type: type)], body)
        for (index, global) in (counts + [firstError, lastError]).enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(50 + index), "state\(index)", [], [
                .loadGlobal(result: value, symbol: global), .returnValue(value),
            ])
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
        const expectedCounts = [
            [1, 4, 3, 3, 0], [1, 0, 0, 0, 0], [1, 1, 0, 0, 0],
            [1, 1, 1, 0, 0], [1, 1, 1, 1, 0], [1, 1, 1, 0, 1],
        ];
        for (let stage = 0; stage < expectedCounts.length; ++stage) {
            const instance = await WebAssembly.instantiate(module);
            const e = instance.exports;
            const result = e.join(BigInt(stage));
            assert.deepEqual(expectedCounts[stage],
                [0, 1, 2, 3, 4].map(i => Number(e["state" + i]())));
            if (stage === 0) {
                const p = Number(result), view = new DataView(e.memory.buffer);
                const data = Number(view.getBigInt64(p, true));
                const length = Number(view.getBigInt64(p + 16, true));
                assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                    "[ok,ok,ok]");
                assert.equal(e.state5(), 0n);
                assert.equal(e.state6(), 0n);
            } else {
                assert.equal(result, 0n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            }
        }
        console.log("all five user-call failures stopped");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "all five user-call failures stopped\n")
    }

    @Test
    func flatStringKeepsItsNominalInterfaces() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID {
            arena.appendExpr(.intLiteral(value))
        }
        func token(_ type: String) -> KIRExprID {
            integer(Int64(bitPattern: UInt64(WasmRuntimeHelpers.stableNominalTypeID(type)) << 9 | 6))
        }
        func call(_ name: String, _ args: [KIRExprID], canThrow: Bool = false) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: canThrow))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let formatted = call("kk_any_to_string", [value, integer(1)])
            body.append(println(interner.intern("__kk_println_raw"), formatted))
        }

        let text = arena.appendExpr(.unit)
        body.append(.constValue(result: text, value: .stringLiteral(interner.intern("a"))))
        let comparable = token("kotlin.Comparable")
        printInt(call("kk_op_is", [text, token("kotlin.String")]))
        printInt(call("kk_op_is", [text, token("kotlin.CharSequence")]))
        printInt(call("kk_op_is", [text, comparable]))
        printInt(call("kk_op_is", [text, token("example.Unrelated")]))
        printInt(call("kk_op_is", [arena.appendExpr(.null), comparable]))

        let plainObject = call("kk_object_new", [integer(3), integer(100)])
        printInt(call("kk_op_is", [plainObject, comparable]))
        let marker = WasmRuntimeHelpers.stableNominalTypeID("example.Marker")
        _ = call("kk_type_register_iface", [integer(100), integer(marker)])
        printInt(call("kk_op_is", [plainObject, token("example.Marker")]))

        let cast = call("kk_op_cast", [text, comparable], canThrow: true)
        body.append(println(interner.intern("__kk_println_raw"), cast))
        body.append(.returnUnit)

        let main = makeFunction(symbol: entry, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [arena.appendDecl(.function(main))])],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: entry)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n1\n1\n0\n0\n0\n1\na\n")
    }

    @Test(arguments: [false, true], [false, true])
    func virtualCallItableUsesReceiverAndArgumentOrTraps(dynamic: Bool, registersMethod: Bool) throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let targetSymbol = SymbolID(rawValue: 2)
        let receiverSymbol = SymbolID(rawValue: 3)
        let argSymbol = SymbolID(rawValue: 4)
        let typeID = Int64(1) << 44
        let interfaceSlot = 3
        let methodSlot = 2
        let argument = arena.appendExpr(.symbolRef(argSymbol))
        let target = makeFunction(
            symbol: targetSymbol,
            name: "target",
            params: [
                KIRParameter(symbol: receiverSymbol, type: TypeID(rawValue: 0)),
                KIRParameter(symbol: argSymbol, type: TypeID(rawValue: 0)),
            ],
            body: [.returnValue(argument)]
        )
        let receiver = arena.appendExpr(.unit)
        let nominalID = arena.appendExpr(.intLiteral(typeID))
        let interfaceIndex = arena.appendExpr(.intLiteral(Int64(interfaceSlot)))
        let methodIndex = arena.appendExpr(.intLiteral(Int64(methodSlot)))
        let targetRef = arena.appendExpr(.symbolRef(targetSymbol))
        let result = arena.appendExpr(.unit)
        let text = arena.appendExpr(.unit)
        var body: [KIRInstruction] = [
            .call(callee: interner.intern("kk_object_new"),
                  arguments: [arena.appendExpr(.intLiteral(3)), arena.appendExpr(.intLiteral(100))],
                  result: receiver, canThrow: false),
            .call(callee: interner.intern("kk_object_register_itable_iface"),
                  arguments: [receiver, nominalID, interfaceIndex],
                  result: nil, canThrow: false),
        ]
        if registersMethod {
            body.append(.call(callee: interner.intern("kk_object_register_itable_method"),
                              arguments: [receiver, interfaceIndex, methodIndex, targetRef],
                              result: nil, canThrow: false))
        }
        let dispatch: KIRDispatchKind = dynamic
            ? .itableDynamic(interfaceTypeID: typeID, methodSlot: methodSlot)
            : .itable(interfaceSlot: interfaceSlot, methodSlot: methodSlot)
        body += [
            .virtualCall(symbol: targetSymbol, callee: interner.intern("target"),
                         receiver: receiver, arguments: [arena.appendExpr(.intLiteral(42))],
                         result: result, canThrow: false, thrownResult: nil, dispatch: dispatch),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: text, canThrow: false),
            println(interner.intern("__kk_println_raw"), text),
            .returnUnit,
        ]
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(
                fileID: FileID(rawValue: 0),
                decls: [arena.appendDecl(.function(main)), arena.appendDecl(.function(target))]
            )],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        if registersMethod {
            #expect(run.status == 0)
            #expect(run.stdout == "42\n")
        } else {
            #expect(run.status != 0)
            #expect(run.stderr.contains("RuntimeError: unreachable"))
            #expect(run.stdout.isEmpty)
        }
    }

    @Test
    func virtualCallLazyUsesHelpersWithoutAnItable() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let initializeSymbol = SymbolID(rawValue: 2)
        let initializer = makeFunction(
            symbol: initializeSymbol, name: "initialize", params: [],
            body: [.returnValue(arena.appendExpr(.intLiteral(7)))]
        )
        let lazyID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy")
        let receiver = arena.appendExpr(.unit)
        let zero = arena.appendExpr(.intLiteral(0))
        var body: [KIRInstruction] = [
            .call(callee: interner.intern("kk_object_new"),
                  arguments: [arena.appendExpr(.intLiteral(7)),
                              arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.LazyImpl")))],
                  result: receiver, canThrow: false),
            .call(callee: interner.intern("kk_lazy_new"),
                  arguments: [receiver, arena.appendExpr(.symbolRef(initializeSymbol)), zero, zero, zero, zero],
                  result: nil, canThrow: false),
        ]
        for (name, slot) in [("isInitialized", 0), ("value", 1), ("isInitialized", 0)] {
            let result = arena.appendExpr(.unit)
            let text = arena.appendExpr(.unit)
            body += [
                .virtualCall(symbol: nil, callee: interner.intern(name), receiver: receiver, arguments: [],
                             result: result, canThrow: false, thrownResult: nil,
                             dispatch: .itableDynamic(interfaceTypeID: lazyID, methodSlot: slot)),
                .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: text, canThrow: false),
                println(interner.intern("__kk_println_raw"), text),
            ]
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(
                fileID: FileID(rawValue: 0),
                decls: [arena.appendDecl(.function(main)), arena.appendDecl(.function(initializer))]
            )],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(run.status == 0)
        #expect(run.stdout == "0\n7\n1\n")
    }
}
