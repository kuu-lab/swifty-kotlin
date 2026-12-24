@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {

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

    @Test(arguments: [false, true])
    func lazyHelperRetriesFailedInitializerWithoutCommittingCache(viaVirtualCall: Bool) throws {
        let arena = KIRArena()
        let initialize = SymbolID(rawValue: 1)
        let attempts = SymbolID(rawValue: 30)
        let expectedError = SymbolID(rawValue: 31)
        let lastError = SymbolID(rawValue: 32)
        let type = TypeSystem().anyType
        var declarations = [attempts, expectedError, lastError].map {
            arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let count = arena.appendExpr(.unit)
        let next = arena.appendExpr(.unit)
        let error = arena.appendExpr(.unit)
        function(1, "initialize", [], [
            .loadGlobal(result: count, symbol: attempts),
            .call(callee: interner.intern("kk_op_add"), arguments: [count, int(1)],
                  result: next, canThrow: false),
            .storeGlobal(value: next, symbol: attempts),
            .jumpIfEqual(lhs: next, rhs: int(1), target: 10),
            .returnValue(int(42)),
            .label(10),
            .call(callee: interner.intern("__kk_illegal_state_exception_new"), arguments: [],
                  result: error, canThrow: false),
            .storeGlobal(value: error, symbol: expectedError),
            .rethrow(value: error),
        ])
        let lazy = arena.appendExpr(.unit)
        function(2, "makeLazy", [], [
            .call(callee: interner.intern("kk_lazy_new"),
                  arguments: [arena.appendExpr(.symbolRef(initialize))],
                  result: lazy, canThrow: false),
            .returnValue(lazy),
        ])
        let parameter = SymbolID(rawValue: 100)
        let param = KIRParameter(symbol: parameter, type: type)
        let object = arena.appendExpr(.symbolRef(parameter))
        let result = arena.appendExpr(.unit)
        let thrown = arena.appendExpr(.unit)
        let getter: KIRInstruction = if viaVirtualCall {
            .virtualCall(symbol: nil, callee: interner.intern("get"), receiver: object, arguments: [],
                         result: result, canThrow: true, thrownResult: thrown,
                         dispatch: .itableDynamic(
                             interfaceTypeID: WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy"),
                             methodSlot: 1
                         ))
        } else {
            .call(callee: interner.intern("kk_lazy_get_value"), arguments: [object],
                  result: result, canThrow: true, thrownResult: thrown)
        }
        function(3, "getValue", [param], [
            .constValue(result: object, value: .symbolRef(parameter)),
            getter,
            .storeGlobal(value: thrown, symbol: lastError),
            .returnValue(result),
        ])
        let object2 = arena.appendExpr(.symbolRef(parameter))
        let initialized = arena.appendExpr(.unit)
        function(4, "isInitialized", [param], [
            .constValue(result: object2, value: .symbolRef(parameter)),
            .call(callee: interner.intern("kk_lazy_is_initialized"), arguments: [object2],
                  result: initialized, canThrow: false),
            .returnValue(initialized),
        ])
        for (index, item) in [("attempts", attempts), ("expectedError", expectedError),
                              ("lastError", lastError)].enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(5 + index), item.0, [], [
                .loadGlobal(result: value, symbol: item.1), .returnValue(value),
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
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports, lazy = e.makeLazy();
        assert.equal(e.isInitialized(lazy), 0n);
        assert.equal(e.attempts(), 0n);
        assert.equal(e.getValue(lazy), 0n);
        const error = e.lastError();
        assert.notEqual(error, 0n);
        assert.equal(error, e.expectedError());
        assert.equal(e.isInitialized(lazy), 0n);
        assert.equal(e.attempts(), 1n);
        assert.equal(e.getValue(lazy), 42n);
        assert.equal(e.lastError(), 0n);
        assert.equal(e.isInitialized(lazy), 1n);
        assert.equal(e.attempts(), 2n);
        assert.equal(e.getValue(lazy), 42n);
        assert.equal(e.lastError(), 0n);
        assert.equal(e.attempts(), 2n);
        console.log("retry preserved exception and cache");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "retry preserved exception and cache\n")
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
