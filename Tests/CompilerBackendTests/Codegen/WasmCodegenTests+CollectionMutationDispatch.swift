@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func iterableScalarHelpersPreserveFirstUserExceptionAcrossAllModes() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        let stage = SymbolID(rawValue: 30)
        let iterator = SymbolID(rawValue: 31)
        let firstError = SymbolID(rawValue: 32)
        let lastError = SymbolID(rawValue: 33)
        let size = SymbolID(rawValue: 34)
        let mode = SymbolID(rawValue: 35)
        let counts = (0..<4).map { SymbolID(rawValue: Int32(40 + $0)) }
        var declarations = ([stage, iterator, firstError, lastError, size, mode] + counts).map {
            arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
        }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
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
        // Cases 1–4 fail at iterator(), hasNext(), next() or compareTo().
        // Cases 5–6 fail specifically on the second hasNext()/next().
        func callback(
            _ index: Int, _ name: String, _ params: [KIRParameter],
            _ success: (inout [KIRInstruction]) -> Void
        ) {
            var body: [KIRInstruction] = []
            let previous = arena.appendExpr(.unit)
            let currentStage = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previous, symbol: counts[index]))
            let next = call("kk_op_add", [previous, int(1)], &body)
            body.append(.storeGlobal(value: next, symbol: counts[index]))
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index + 1)), target: 10))
            if index == 1 || index == 2 {
                body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index + 4)), target: 12))
                body.append(.jump(13))
                body.append(.label(12))
                body.append(.jumpIfEqual(lhs: next, rhs: int(2), target: 10))
                body.append(.label(13))
            }
            success(&body)
            body.append(.label(10))
            let error = call("__kk_illegal_state_exception_new", [], &body)
            let previousError = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previousError, symbol: firstError))
            body.append(.jumpIfEqual(lhs: previousError, rhs: int(0), target: 11))
            body.append(.rethrow(value: error))
            body.append(.label(11))
            body.append(.storeGlobal(value: error, symbol: firstError))
            body.append(.rethrow(value: error))
            function(Int32(index + 1), name, params, body)
        }
        callback(0, "createIterator", [parameter]) { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: iterator))
            body.append(.returnValue(value))
        }
        callback(1, "hasNext", [parameter]) { body in
            let count = arena.appendExpr(.unit)
            let length = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: counts[2]))
            body.append(.loadGlobal(result: length, symbol: size))
            let hasNext = call("kk_op_lt", [count, length], &body)
            body.append(.returnValue(hasNext))
        }
        callback(2, "next", [parameter]) { body in
            let currentStage = arena.appendExpr(.unit)
            let currentMode = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.loadGlobal(result: currentMode, symbol: mode))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(4), target: 20))
            body.append(.jumpIfEqual(lhs: currentMode, rhs: int(2), target: 21))
            body.append(.returnValue(int(7)))
            body.append(.label(20))
            let object = call("kk_object_new", [
                int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Comparable")),
            ], &body)
            _ = call("kk_object_register_itable_iface", [
                object, int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.Comparable")), int(0),
            ], &body)
            _ = call("kk_object_register_itable_method", [
                object, int(0), int(0), arena.appendExpr(.symbolRef(SymbolID(rawValue: 4))),
            ], &body)
            body.append(.returnValue(object))
            body.append(.label(21))
            let boxed = call("__kk_wasm_box_double", [arena.appendExpr(.doubleLiteral(2.5))], &body)
            body.append(.returnValue(boxed))
        }
        callback(3, "compareTo", [
            parameter, KIRParameter(symbol: SymbolID(rawValue: 101), type: type),
        ]) { body in
            body.append(.returnValue(int(0)))
        }

        let names = [
            "count", "sum_int", "sum_fp", "min", "max", "min_or_null", "max_or_null",
            "first", "first_or_null", "last", "last_or_null", "single", "single_or_null",
            "element_at", "element_at_or_null",
        ]
        for (index, name) in names.enumerated() {
            let stageParam = SymbolID(rawValue: 102)
            let stageExpr = arena.appendExpr(.symbolRef(stageParam))
            let sizeParam = SymbolID(rawValue: 103)
            let sizeExpr = arena.appendExpr(.symbolRef(sizeParam))
            var body: [KIRInstruction] = [
                .constValue(result: stageExpr, value: .symbolRef(stageParam)),
                .storeGlobal(value: stageExpr, symbol: stage),
                .constValue(result: sizeExpr, value: .symbolRef(sizeParam)),
                .storeGlobal(value: sizeExpr, symbol: size),
                .storeGlobal(value: int(Int64(index)), symbol: mode),
            ]
            for global in counts + [firstError, lastError] {
                body.append(.storeGlobal(value: int(0), symbol: global))
            }
            func object(_ name: String) -> KIRExprID {
                call("kk_object_new",
                     [int(2), int(WasmRuntimeHelpers.stableNominalTypeID(name))], &body)
            }
            let source = object("test.Iterable")
            let iteratorObject = object("test.Iterator")
            body.append(.storeGlobal(value: iteratorObject, symbol: iterator))
            func register(_ value: KIRExprID, _ name: String, _ methods: [(Int64, Int32)]) {
                _ = call("kk_object_register_itable_iface",
                         [value, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0)], &body)
                for (slot, id) in methods {
                    _ = call("kk_object_register_itable_method", [
                        value, int(0), int(slot), arena.appendExpr(.symbolRef(SymbolID(rawValue: id))),
                    ], &body)
                }
            }
            register(source, "kotlin.collections.Iterable", [(0, 1)])
            register(iteratorObject, "kotlin.collections.Iterator", [(0, 2), (1, 3)])
            let thrown = arena.appendExpr(.unit)
            let indexParam = SymbolID(rawValue: 104)
            let indexExpr = arena.appendExpr(.symbolRef(indexParam))
            if index >= 13 { body.append(.constValue(result: indexExpr, value: .symbolRef(indexParam))) }
            let arguments = index >= 13 ? [source, indexExpr] : [source]
            let result = call("__kk_wasm_iterable_" + name, arguments, &body, thrown: thrown)
            body.append(.storeGlobal(value: thrown, symbol: lastError))
            body.append(.returnValue(result))
            function(Int32(10 + index), "probe\(index)",
                     ([stageParam, sizeParam] + (index >= 13 ? [indexParam] : [])).map { KIRParameter(symbol: $0, type: type) }, body)
        }
        for (index, global) in (counts + [firstError, lastError]).enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(50 + index), "state\(index)", [], [
                .loadGlobal(result: value, symbol: global), .returnValue(value),
            ])
        }
        let errorArg = arena.appendExpr(.symbolRef(parameter.symbol))
        var messageBody: [KIRInstruction] = [.constValue(result: errorArg, value: .symbolRef(parameter.symbol))]
        let message = call("__kk_throwable_message", [errorArg], &messageBody)
        messageBody.append(.returnValue(message))
        function(60, "throwableMessage", [parameter], messageBody)
        function(61, "boundsErrorType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.IndexOutOfBoundsException"))),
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
        const failureCounts = {
            1: [1, 0, 0, 0], 2: [1, 1, 0, 0], 3: [1, 1, 1, 0],
            4: [1, 2, 2, 1], 5: [1, 2, 1, 0], 6: [1, 2, 2, 0],
        };
        let tested = 0;
        for (let mode = 0; mode < 15; ++mode) {
            const standardSize = mode === 11 || mode === 12 ? 1 : 3;
            const cases = [[0, standardSize], [0, 0], [1, standardSize], [2, standardSize],
                [3, standardSize], [5, standardSize], [6, standardSize]];
            if (mode >= 3 && mode <= 6) cases.push([4, 3]);
            for (const [stage, size] of cases) {
                const instance = await WebAssembly.instantiate(module);
                const e = instance.exports, result = mode >= 13
                    ? e["probe" + mode](BigInt(stage), BigInt(size), 1n)
                    : e["probe" + mode](BigInt(stage), BigInt(size));
                const counts = [0, 1, 2, 3].map(i => Number(e["state" + i]()));
                const first = mode === 7 || mode === 8;
                const single = mode === 11 || mode === 12;
                const failure = stage !== 0 && !(stage === 5 && first)
                    && !(stage === 6 && (first || single));
                if (failure) {
                    assert.deepEqual(counts, failureCounts[stage]);
                    assert.equal(result, 0n);
                    assert.notEqual(e.state4(), 0n);
                    assert.equal(e.state5(), e.state4());
                } else {
                    const visits = size === 0 ? 0 : first || single ? 1 : mode >= 13 ? 2 : size;
                    const hasNext = size === 0 ? 1 : first ? 1 : mode >= 13 ? 2 : visits + 1;
                    assert.deepEqual(counts, [1, hasNext, visits, 0]);
                    assert.equal(e.state4(), 0n);
                    const nullable = [5, 6, 8, 10, 12, 14].includes(mode);
                    if (size === 0 && mode >= 3 && !nullable) {
                        assert.notEqual(e.state5(), 0n);
                    } else {
                        assert.equal(e.state5(), 0n);
                        if (mode === 2) {
                            const view = new DataView(new ArrayBuffer(8));
                            view.setBigInt64(0, result, true);
                            assert.equal(view.getFloat64(0, true), size * 2.5);
                        } else {
                            const expected = mode === 0 ? BigInt(size) : mode === 1 ? BigInt(size * 7)
                                : size === 0 ? -9223372036854775808n : 7n;
                            assert.equal(result, expected);
                        }
                    }
                }
                ++tested;
            }
        }
        for (const mode of [13, 14]) {
            for (const [index, stage, size, counts] of [
                [-1n, 1n, 3n, [0n,0n,0n]], [-17n, 0n, 3n, [0n,0n,0n]],
                [-2147483648n, 2n, 0n, [0n,0n,0n]], [0n, 0n, 0n, [1n,1n,0n]],
                [3n, 0n, 3n, [1n,4n,3n]], [2147483647n, 0n, 3n, [1n,4n,3n]],
            ]) {
                const e = (await WebAssembly.instantiate(module)).exports;
                const result = e["probe" + mode](stage, size, index);
                assert.deepEqual([e.state0(), e.state1(), e.state2()], counts);
                assert.equal(e.state4(), 0n);
                if (mode === 14) {
                    assert.equal(result, -9223372036854775808n);
                    assert.equal(e.state5(), 0n);
                } else {
                    assert.equal(result, 0n);
                    assert.notEqual(e.state5(), 0n);
                    const error = Number(e.state5()), view = new DataView(e.memory.buffer);
                    assert.equal(view.getBigInt64(error - 16, true), e.boundsErrorType());
                    const ptr = Number(e.throwableMessage(e.state5()));
                    const data = Number(view.getBigInt64(ptr, true)), length = Number(view.getBigInt64(ptr + 16, true));
                    assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                        "Collection doesn't contain element at index " + index + ".");
                }
                ++tested;
            }
            for (const [index, counts] of [[0n, [1n,1n,1n]], [2n, [1n,3n,3n]]]) {
                const e = (await WebAssembly.instantiate(module)).exports;
                assert.equal(e["probe" + mode](0n, 3n, index), 7n);
                assert.equal(e.state5(), 0n);
                assert.deepEqual([e.state0(), e.state1(), e.state2()], counts);
                ++tested;
            }
        }
        console.log(tested + " scalar cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "125 scalar cases\n")
    }

    @Test
    func invokesSourceMapPutAndListMutationsBeforeBoxedStorageUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let put = SymbolID(rawValue: 2)
        let add = SymbolID(rawValue: 3)
        let throwingPut = SymbolID(rawValue: 4)
        let throwingAdd = SymbolID(rawValue: 5)
        let set = SymbolID(rawValue: 6)
        let throwingSet = SymbolID(rawValue: 7)
        let removeAt = SymbolID(rawValue: 8)
        let throwingRemoveAt = SymbolID(rawValue: 9)
        let clear = SymbolID(rawValue: 13)
        let throwingClear = SymbolID(rawValue: 14)
        let addAt = SymbolID(rawValue: 15)
        let throwingAddAt = SymbolID(rawValue: 16)
        let throwingEquals = SymbolID(rawValue: 17)
        let laterEquals = SymbolID(rawValue: 18)
        let distinctIterator = SymbolID(rawValue: 19)
        let distinctHasNext = SymbolID(rawValue: 20)
        let distinctNext = SymbolID(rawValue: 21)
        let distinctIndex = SymbolID(rawValue: 30)
        let distinctFirst = SymbolID(rawValue: 31)
        let printlnRaw = interner.intern("__kk_println_raw")

        func constant(_ kind: KIRExprKind, into body: inout [KIRInstruction]) -> KIRExprID {
            let id = arena.appendExpr(kind)
            body.append(.constValue(result: id, value: kind))
            return id
        }

        func call(
            _ name: String, _ args: [KIRExprID],
            thrownResult: KIRExprID? = nil, into body: inout [KIRInstruction]
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(name), arguments: args, result: result,
                canThrow: thrownResult != nil, thrownResult: thrownResult
            ))
            return result
        }

        func implementation(
            _ symbol: SymbolID, arity: Int, result: String, throwsError: Bool, returnsResult: Bool = false
        ) -> KIRDeclID {
            let parameters = (0..<arity).map { i in
                KIRParameter(symbol: SymbolID(rawValue: 10 + Int32(i)), type: TypeID(rawValue: 0))
            }
            var body: [KIRInstruction] = []
            let message = constant(.stringLiteral(interner.intern(result)), into: &body)
            if throwsError {
                let error = call("__kk_exception_new_message", [message], into: &body)
                body.append(.rethrow(value: error))
            } else if returnsResult {
                body.append(.returnValue(message))
            } else {
                body.append(println(printlnRaw, message))
                let zero = constant(.intLiteral(0), into: &body)
                body.append(.returnValue(zero))
            }
            return arena.appendDecl(.function(makeFunction(
                symbol: symbol, name: "customMutation\(symbol.rawValue)", params: parameters, body: body
            )))
        }

        let eqParameters = [
            KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0)),
            KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0)),
        ]
        var firstEqualsBody: [KIRInstruction] = []
        let eqReceiver = constant(.symbolRef(eqParameters[0].symbol), into: &firstEqualsBody)
        let firstMessage = constant(.stringLiteral(interner.intern("set first equals")), into: &firstEqualsBody)
        firstEqualsBody.append(println(printlnRaw, firstMessage))
        firstEqualsBody.append(.rethrow(value: eqReceiver))
        var laterEqualsBody: [KIRInstruction] = []
        let eqArgument = constant(.symbolRef(eqParameters[1].symbol), into: &laterEqualsBody)
        let laterMessage = constant(.stringLiteral(interner.intern("set later equals")), into: &laterEqualsBody)
        laterEqualsBody.append(println(printlnRaw, laterMessage))
        let laterMatch = call("kk_op_eq", [
            eqArgument, constant(.intLiteral(77), into: &laterEqualsBody),
        ], into: &laterEqualsBody)
        laterEqualsBody.append(.returnValue(laterMatch))

        let iteratorParameters = [eqParameters[0]]
        var iteratorBody: [KIRInstruction] = []
        let iteratorReceiver = constant(.symbolRef(iteratorParameters[0].symbol), into: &iteratorBody)
        iteratorBody.append(.returnValue(iteratorReceiver))

        var hasNextBody: [KIRInstruction] = []
        let hasIndex = arena.appendExpr(.unit)
        hasNextBody.append(.loadGlobal(result: hasIndex, symbol: distinctIndex))
        let twoNext = constant(.intLiteral(2), into: &hasNextBody)
        hasNextBody.append(.jumpIfEqual(lhs: hasIndex, rhs: twoNext, target: 200))
        let yes = constant(.intLiteral(1), into: &hasNextBody)
        hasNextBody.append(.returnValue(yes))
        hasNextBody.append(.label(200))
        let poisonText = constant(.stringLiteral(interner.intern("distinct poison hasNext")), into: &hasNextBody)
        hasNextBody.append(println(printlnRaw, poisonText))
        let poison = call("__kk_illegal_state_exception_new", [], into: &hasNextBody)
        hasNextBody.append(.rethrow(value: poison))

        var nextBody: [KIRInstruction] = []
        let nextIndex = arena.appendExpr(.unit)
        nextBody.append(.loadGlobal(result: nextIndex, symbol: distinctIndex))
        let noNext = constant(.intLiteral(0), into: &nextBody)
        nextBody.append(.jumpIfEqual(lhs: nextIndex, rhs: noNext, target: 201))
        let secondNext = constant(.intLiteral(2), into: &nextBody)
        nextBody.append(.storeGlobal(value: secondNext, symbol: distinctIndex))
        let secondValue = constant(.intLiteral(77), into: &nextBody)
        nextBody.append(.returnValue(secondValue))
        nextBody.append(.label(201))
        let firstNext = constant(.intLiteral(1), into: &nextBody)
        nextBody.append(.storeGlobal(value: firstNext, symbol: distinctIndex))
        let firstValue = arena.appendExpr(.unit)
        nextBody.append(.loadGlobal(result: firstValue, symbol: distinctFirst))
        nextBody.append(.returnValue(firstValue))

        var body: [KIRInstruction] = []
        func install(_ interface: String, slot: Int64, implementation: SymbolID) -> KIRExprID {
            let zero = constant(.intLiteral(0), into: &body)
            let type = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("test.\(interface)")), into: &body)
            // Interface-map and vtable pointers occupy the first two body words.
            let layoutWords = constant(.intLiteral(2), into: &body)
            let receiver = call("kk_object_new", [layoutWords, type], into: &body)
            let iface = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID(interface)), into: &body)
            let slotID = constant(.intLiteral(slot), into: &body)
            let function = constant(.symbolRef(implementation), into: &body)
            _ = call("kk_object_register_itable_iface", [receiver, iface, zero], into: &body)
            _ = call("kk_object_register_itable_method", [receiver, zero, slotID, function], into: &body)
            return receiver
        }

        func emitInteger(_ value: KIRExprID) {
            let tag = constant(.intLiteral(1), into: &body)
            let text = call("kk_any_to_string", [value, tag], into: &body)
            body.append(println(printlnRaw, text))
        }

        let zero = constant(.intLiteral(0), into: &body)
        let one = constant(.intLiteral(1), into: &body)
        let two = constant(.intLiteral(2), into: &body)
        let emptyArray = call("kk_array_new", [zero], into: &body)
        let key = constant(.stringLiteral(interner.intern("key")), into: &body)
        let value = constant(.stringLiteral(interner.intern("value")), into: &body)
        let map = call("__kk_linked_hash_map_of_pairs", [emptyArray, zero], into: &body)
        _ = call("__kk_mutable_map_put", [map, key, value], into: &body)
        let oldValue = call("__kk_map_get", [map, key], into: &body)
        body.append(println(printlnRaw, oldValue))
        emitInteger(call("__kk_map_size", [map], into: &body))
        let list = call("__kk_array_list_of", [emptyArray, zero], into: &body)
        _ = call("__kk_mutable_list_add", [list, value], into: &body)
        let oldElement = call("__kk_list_get", [list, zero], into: &body)
        body.append(println(printlnRaw, oldElement))
        emitInteger(call("__kk_list_size", [list], into: &body))
        let view = call("kk_list_subList", [list, zero, one], into: &body)
        let previous = call("__kk_mutable_list_set", [list, zero, key], into: &body)
        body.append(println(printlnRaw, previous))
        let observedInView = call("__kk_list_get", [view, zero], into: &body)
        body.append(println(printlnRaw, observedInView))
        let oldView = call("__kk_mutable_list_set", [view, zero, value], into: &body)
        body.append(println(printlnRaw, oldView))
        let replacementInParent = call("__kk_list_get", [list, zero], into: &body)
        body.append(println(printlnRaw, replacementInParent))

        let firstEqualsObject = call("__kk_illegal_state_exception_new", [], into: &body)
        let laterEqualsObject = call("kk_object_new", [
            two, constant(.intLiteral(4242), into: &body),
        ], into: &body)
        let setElements = call("kk_array_new", [two], into: &body)
        _ = call("kk_array_set", [setElements, zero, firstEqualsObject], into: &body)
        _ = call("kk_array_set", [setElements, one, laterEqualsObject], into: &body)
        let mutableSet = call("__kk_hash_set_of", [setElements, two], into: &body)
        let setVersion = call("__kk_wasm_list_modcount", [mutableSet], into: &body)
        // A duplicate identity match must not reach the later throwing equals override.
        let duplicateElements = call("kk_array_new", [two], into: &body)
        _ = call("kk_array_set", [duplicateElements, zero, laterEqualsObject], into: &body)
        _ = call("kk_array_set", [duplicateElements, one, firstEqualsObject], into: &body)
        let duplicateSet = call("__kk_hash_set_of", [duplicateElements, two], into: &body)
        let duplicateVersion = call("__kk_wasm_list_modcount", [duplicateSet], into: &body)
        // Register after construction so initial set deduplication cannot call these overrides.
        _ = call("kk_object_register_equals_override", [
            firstEqualsObject, constant(.symbolRef(throwingEquals), into: &body),
        ], into: &body)
        _ = call("kk_object_register_equals_override", [
            laterEqualsObject, constant(.symbolRef(laterEquals), into: &body),
        ], into: &body)
        let duplicateError = arena.appendExpr(.unit)
        let duplicateResult = call("__kk_mutable_set_add", [duplicateSet, laterEqualsObject],
                                   thrownResult: duplicateError, into: &body)
        emitInteger(call("kk_op_eq", [duplicateError, zero], into: &body))
        emitInteger(call("kk_op_eq", [duplicateResult, zero], into: &body))
        emitInteger(call("__kk_set_size", [duplicateSet], into: &body))
        emitInteger(call("kk_op_eq", [
            call("__kk_wasm_list_modcount", [duplicateSet], into: &body), duplicateVersion,
        ], into: &body))
        for (name, target) in [("__kk_mutable_set_add", Int64(88)), ("__kk_mutable_set_remove", Int64(77))] {
            let exception = arena.appendExpr(.unit)
            let result = call(name, [mutableSet, constant(.intLiteral(target), into: &body)],
                              thrownResult: exception, into: &body)
            emitInteger(call("kk_op_eq", [exception, firstEqualsObject], into: &body))
            emitInteger(call("kk_op_eq", [result, zero], into: &body))
            emitInteger(call("__kk_set_size", [mutableSet], into: &body))
            emitInteger(call("kk_op_eq", [
                call("__kk_wasm_list_modcount", [mutableSet], into: &body), setVersion,
            ], into: &body))
        }
        // The distinct helper must not even probe the source iterator after its addition throws.
        let distinctType = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("test.DistinctIterable")), into: &body)
        // Reserve both object body words used by interface-map and vtable pointers.
        let distinctSource = call("kk_object_new", [two, distinctType], into: &body)
        let iterableType = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.Iterable")), into: &body)
        _ = call("kk_object_register_itable_iface", [distinctSource, iterableType, zero], into: &body)
        _ = call("kk_object_register_itable_method", [
            distinctSource, zero, zero, constant(.symbolRef(distinctIterator), into: &body),
        ], into: &body)
        let iteratorType = constant(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.Iterator")), into: &body)
        _ = call("kk_object_register_itable_iface", [distinctSource, iteratorType, one], into: &body)
        for (slot, method) in [(Int64(0), distinctHasNext), (Int64(1), distinctNext)] {
            _ = call("kk_object_register_itable_method", [
                distinctSource, one, constant(.intLiteral(slot), into: &body),
                constant(.symbolRef(method), into: &body),
            ], into: &body)
        }
        body.append(.storeGlobal(value: zero, symbol: distinctIndex))
        body.append(.storeGlobal(value: firstEqualsObject, symbol: distinctFirst))
        let distinctThrown = arena.appendExpr(.unit)
        let distinctResult = call("__kk_wasm_iterable_distinct", [distinctSource],
                                  thrownResult: distinctThrown, into: &body)
        emitInteger(call("kk_op_eq", [distinctThrown, firstEqualsObject], into: &body))
        emitInteger(call("kk_op_eq", [distinctResult, zero], into: &body))
        let observedIndex = arena.appendExpr(.unit)
        body.append(.loadGlobal(result: observedIndex, symbol: distinctIndex))
        emitInteger(observedIndex)

        let ordinaryMap = install("kotlin.collections.MutableMap", slot: 0, implementation: put)
        let ordinaryList = install("kotlin.collections.MutableList", slot: 2, implementation: add)
        let failingMap = install("kotlin.collections.MutableMap", slot: 0, implementation: throwingPut)
        let failingList = install("kotlin.collections.MutableList", slot: 2, implementation: throwingAdd)
        let ordinarySet = install("kotlin.collections.MutableList", slot: 1, implementation: set)
        let failingSet = install("kotlin.collections.MutableList", slot: 1, implementation: throwingSet)
        let ordinaryRemoveAt = install("kotlin.collections.MutableList", slot: 6, implementation: removeAt)
        let failingRemoveAt = install("kotlin.collections.MutableList", slot: 6, implementation: throwingRemoveAt)
        let ordinaryClear = install("kotlin.collections.MutableList", slot: 8, implementation: clear)
        let failingClear = install("kotlin.collections.MutableList", slot: 8, implementation: throwingClear)
        let ordinaryAddAt = install("kotlin.collections.MutableList", slot: 3, implementation: addAt)
        let failingAddAt = install("kotlin.collections.MutableList", slot: 3, implementation: throwingAddAt)
        _ = call("__kk_mutable_map_put", [ordinaryMap, one, two], into: &body)
        _ = call("__kk_mutable_list_add", [ordinaryList, two], into: &body)
        let sourcePrevious = call("__kk_mutable_list_set", [ordinarySet, zero, value], into: &body)
        body.append(println(printlnRaw, sourcePrevious))
        let removedBySource = call("__kk_mutable_list_removeAt", [ordinaryRemoveAt, one], into: &body)
        body.append(println(printlnRaw, removedBySource))
        _ = call("__kk_mutable_list_clear_checked", [ordinaryClear], into: &body)
        _ = call("__kk_mutable_list_add_at", [ordinaryAddAt, one, value], into: &body)
        let elements = call("kk_array_new", [one], into: &body)
        _ = call("kk_array_set", [elements, zero, value], into: &body)
        let readOnly = call("__kk_list_of", [elements, one], into: &body)

        for (index, mutation) in [
            ("__kk_mutable_map_put", [failingMap, one, two], "caught put"),
            ("__kk_mutable_list_add", [failingList, two], "caught add"),
            ("__kk_mutable_list_set", [failingSet, zero, value], "caught source set"),
            ("__kk_mutable_list_removeAt", [failingRemoveAt, one], "caught source removeAt"),
            ("__kk_mutable_list_clear_checked", [failingClear], "caught source clear"),
            ("__kk_mutable_list_add_at", [failingAddAt, one, value], "caught source addAt"),
            ("__kk_mutable_list_set", [list, two, value], "caught out-of-bounds set"),
            ("__kk_mutable_list_set", [readOnly, zero, key], "caught read-only set"),
        ].enumerated() {
            let exception = arena.appendExpr(.unit)
            _ = call(mutation.0, mutation.1, thrownResult: exception, into: &body)
            let caught = Int32(100 + index * 2)
            body.append(.jumpIfNotNull(value: exception, target: caught))
            let missed = constant(.stringLiteral(interner.intern("missed exception")), into: &body)
            body.append(println(printlnRaw, missed))
            body.append(.jump(caught + 1))
            body.append(.label(caught))
            let message = constant(.stringLiteral(interner.intern(mutation.2)), into: &body)
            body.append(println(printlnRaw, message))
            body.append(.label(caught + 1))
        }

        let unchangedElement = call("__kk_list_get", [readOnly, zero], into: &body)
        body.append(println(printlnRaw, unchangedElement))
        let unsupportedMap = WasmRuntimeHelpers.stableNominalTypeID("kotlin.UnsupportedOperationException")
        let unsupportedMapToken = constant(.intLiteral(Int64(bitPattern: UInt64(unsupportedMap) << 9 | 6)), into: &body)
        let mapKeys = call("kk_array_new", [one], into: &body)
        let mapValues = call("kk_array_new", [one], into: &body)
        _ = call("kk_array_set", [mapKeys, zero, key], into: &body)
        _ = call("kk_array_set", [mapValues, zero, value], into: &body)
        let readOnlyMap = call("__kk_map_of", [mapKeys, mapValues, one], into: &body)
        for (helper, arguments) in [
            ("__kk_wasm_mutable_map_put_storage", [readOnlyMap, key, key]),
            ("__kk_mutable_map_remove", [readOnlyMap, key]),
        ] {
            let exception = arena.appendExpr(.unit)
            let result = call(helper, arguments, thrownResult: exception, into: &body)
            emitInteger(result)
            emitInteger(call("kk_op_is", [exception, unsupportedMapToken], into: &body))
            emitInteger(call("__kk_map_size", [readOnlyMap], into: &body))
            body.append(println(printlnRaw, call("__kk_map_get", [readOnlyMap, key], into: &body)))
        }
        body.append(.returnUnit)

        let declarations = [
            arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body))),
            implementation(put, arity: 3, result: "custom put", throwsError: false),
            implementation(add, arity: 2, result: "custom add", throwsError: false),
            implementation(throwingPut, arity: 3, result: "put", throwsError: true),
            implementation(throwingAdd, arity: 2, result: "add", throwsError: true),
            implementation(set, arity: 3, result: "custom old value", throwsError: false, returnsResult: true),
            implementation(throwingSet, arity: 3, result: "set", throwsError: true),
            implementation(removeAt, arity: 2, result: "custom removed value", throwsError: false, returnsResult: true),
            implementation(throwingRemoveAt, arity: 2, result: "removeAt", throwsError: true),
            implementation(clear, arity: 1, result: "custom clear", throwsError: false),
            implementation(throwingClear, arity: 1, result: "clear", throwsError: true),
            implementation(addAt, arity: 3, result: "custom indexed add", throwsError: false),
            implementation(throwingAddAt, arity: 3, result: "addAt", throwsError: true),
            arena.appendDecl(.function(makeFunction(symbol: throwingEquals, name: "throwingSetEquals",
                                                   params: eqParameters, body: firstEqualsBody))),
            arena.appendDecl(.function(makeFunction(symbol: laterEquals, name: "laterSetEquals",
                                                   params: eqParameters, body: laterEqualsBody))),
            arena.appendDecl(.function(makeFunction(symbol: distinctIterator, name: "distinctIterator",
                                                   params: iteratorParameters, body: iteratorBody))),
            arena.appendDecl(.function(makeFunction(symbol: distinctHasNext, name: "distinctHasNext",
                                                   params: iteratorParameters, body: hasNextBody))),
            arena.appendDecl(.function(makeFunction(symbol: distinctNext, name: "distinctNext",
                                                   params: iteratorParameters, body: nextBody))),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_wasm_mutable"))
        #expect(!names.contains("$stub___kk_mutable_list_set"))
        #expect(!names.contains("$stub___kk_mutable_list_clear_checked"))
        #expect(!names.contains("$stub___kk_mutable_list_add_at"))
        #expect(!names.contains("$stub___kk_mutable_list_removeAt"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == [
            "value", "1", "value", "1", "value", "key", "key", "value",
            "1", "1", "2", "1",
            "set first equals", "1", "1", "2", "1",
            "set first equals", "1", "1", "2", "1",
            "set first equals", "1", "1", "2",
            "custom put", "custom add", "custom old value", "custom removed value", "custom clear", "custom indexed add", "caught put", "caught add",
            "caught source set", "caught source removeAt", "caught source clear", "caught source addAt",
            "caught out-of-bounds set", "caught read-only set", "value",
            "0", "1", "1", "value", "0", "1", "1", "value", "",
        ].joined(separator: "\n"))
    }

    @Test
    func checkedMapValuesDispatchesRegisteredGetterUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let getter = SymbolID(rawValue: 2)
        let throwingGetter = SymbolID(rawValue: 3)
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let rawPrint = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func report(_ value: KIRExprID) {
            body.append(println(rawPrint, call("kk_any_to_string", [value, int(1)])))
        }
        let zero = int(0), one = int(1), two = int(2)
        let keys = call("kk_array_new", [two])
        let values = call("kk_array_new", [two])
        for (index, key) in [(zero, one), (one, two)] {
            _ = call("kk_array_set", [keys, index, key])
            _ = call("kk_array_set", [values, index, int(10)])
        }
        let map = call("__kk_hash_map_of", [keys, values, two])
        let thrown = arena.appendExpr(.unit)
        let view = call("__kk_map_values_checked", [map], thrown: thrown)
        report(call("__kk_list_size", [view]))
        report(call("__kk_list_get", [view, zero]))
        report(call("__kk_list_get", [view, one]))
        report(call("kk_op_eq", [thrown, zero]))

        func install(_ object: KIRExprID, _ implementation: SymbolID) {
            _ = call("kk_object_register_itable_iface", [
                object, int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.Map")), zero,
            ])
            _ = call("kk_object_register_itable_method", [object, zero, int(7), arena.appendExpr(.symbolRef(implementation))])
        }
        let custom = call("kk_object_new", [two, int(WasmRuntimeHelpers.stableNominalTypeID("test.ValuesMap"))])
        install(custom, getter)
        let customThrown = arena.appendExpr(.unit)
        let customValues = call("__kk_map_values_checked", [custom], thrown: customThrown)
        report(call("__kk_list_size", [customValues]))
        report(call("__kk_list_get", [customValues, zero]))
        report(call("kk_op_eq", [customThrown, zero]))

        // Throw the receiver itself so checking identity is stronger than checking only its type.
        let error = call("__kk_illegal_state_exception_new", [])
        install(error, throwingGetter)
        let customFailure = arena.appendExpr(.unit)
        let failedValue = call("__kk_map_values_checked", [error], thrown: customFailure)
        report(call("kk_op_eq", [failedValue, zero]))
        report(call("kk_op_eq", [customFailure, error]))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let getterArray = arena.appendExpr(.unit)
        let getterList = arena.appendExpr(.unit)
        let getterDecl = arena.appendDecl(.function(makeFunction(
            symbol: getter, name: "customValues", params: [receiver], body: [
                .call(callee: interner.intern("kk_array_new"), arguments: [one], result: getterArray, canThrow: false),
                .call(callee: interner.intern("kk_array_set"), arguments: [getterArray, zero, int(99)], result: nil, canThrow: false),
                .call(callee: interner.intern("__kk_list_of"), arguments: [getterArray, one], result: getterList, canThrow: false),
                .returnValue(getterList),
            ]
        )))
        let throwingDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingGetter, name: "throwingValues", params: [receiver],
            body: [.rethrow(value: arena.appendExpr(.symbolRef(receiver.symbol)))]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry, getterDecl, throwingDecl])], arena: arena)
        let result = try #require(runUnderNode(try emit(module, entry: main)))
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "2\n10\n10\n1\n1\n99\n1\n1\n1\n")
    }

    @Test
    func freezeKeepsListIdentityAndRejectsWritesThroughExistingViews() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, integer(1)])))
        }

        let zero = integer(0)
        let one = integer(1)
        let array = call("kk_array_new", [zero])
        let list = call("__kk_array_list_of", [array, zero])
        _ = call("__kk_mutable_list_add", [list, integer(10)])
        let view = call("kk_list_subList", [list, zero, one])
        let nested = call("kk_list_subList", [view, zero, one])
        printInt(call("__kk_array_list_is_read_only", [list]))
        printInt(call("__kk_mutable_list_set", [view, zero, integer(20)]))
        let before = call("__kk_wasm_list_modcount", [list])
        let frozen = call("__kk_builder_list_freeze", [list])
        printInt(call("kk_op_eq", [frozen, list]))
        printInt(call("__kk_array_list_is_read_only", [list]))
        printInt(call("__kk_array_list_is_read_only", [view])) // local flag, not root's
        let after = call("__kk_wasm_list_modcount", [list])
        printInt(call("kk_op_eq", [before, after]))

        let unsupported = WasmRuntimeHelpers.stableNominalTypeID("kotlin.UnsupportedOperationException")
        let token = integer(Int64(bitPattern: UInt64(unsupported) << 9 | 6))
        for receiver in [list, view, nested] {
            let thrown = arena.appendExpr(.unit)
            _ = call("__kk_mutable_list_set", [receiver, zero, integer(30)], thrown: thrown)
            printInt(call("kk_op_is", [thrown, token]))
        }
        printInt(call("__kk_list_get", [nested, zero]))
        printInt(call("__kk_array_list_is_read_only", [array])) // unrelated storage
        let untouched = call("__kk_builder_list_freeze", [array])
        printInt(call("kk_op_eq", [untouched, array]))
        let firstKey = call("__kk_illegal_state_exception_new", [])
        let two = integer(2), three = integer(3)
        let keys = call("kk_array_new", [three])
        let values = call("kk_array_new", [three])
        for (index, key, value) in [(zero, firstKey, integer(11)), (one, two, integer(22)), (two, three, integer(33))] {
            _ = call("kk_array_set", [keys, index, key])
            _ = call("kk_array_set", [values, index, value])
        }
        let map = call("__kk_hash_map_of", [keys, values, three])
        _ = call("kk_object_register_equals_override", [firstKey, arena.appendExpr(.symbolRef(throwingEquals))])
        for (name, arguments) in [
            ("__kk_wasm_map_entry", [map, two]),
            ("__kk_map_entries", [map]),
            ("__kk_map_entries_checked", [map]),
        ] {
            let thrown = arena.appendExpr(.unit)
            let result = call(name, arguments, thrown: thrown)
            printInt(call("kk_op_eq", [thrown, firstKey]))
            printInt(call("kk_op_eq", [result, zero]))
            printInt(call("__kk_map_size", [map]))
        }
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let receiver = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let argument = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let throwingDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingMapEntryKeyEquals", params: [receiver, argument],
            body: [
                println(printlnRaw, arena.appendExpr(.stringLiteral(interner.intern("map entry key equals")))),
                .rethrow(value: arena.appendExpr(.symbolRef(receiver.symbol))),
            ]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry, throwingDecl])], arena: arena)
        let result = try #require(runUnderNode(try emit(module, entry: main)))
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "0\n10\n1\n1\n0\n1\n1\n1\n1\n20\n0\n1\nmap entry key equals\n1\n1\n3\nmap entry key equals\n1\n1\n3\nmap entry key equals\n1\n1\n3\n")
    }


    @Test
    func checkedAppendReportsTypedExceptionsForFrozenListsAndViews() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, integer(1)])))
        }
        func token(_ name: String) -> KIRExprID {
            let type = WasmRuntimeHelpers.stableNominalTypeID(name)
            return integer(Int64(bitPattern: UInt64(type) << 9 | 6))
        }

        let zero = integer(0)
        let one = integer(1)
        let root = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        func append(_ receiver: KIRExprID, _ value: Int64) -> KIRExprID {
            let thrown = arena.appendExpr(.unit)
            let added = call("__kk_mutable_list_add", [receiver, integer(value)], thrown: thrown)
            printInt(added)
            return thrown
        }
        func reports(_ thrown: KIRExprID, _ type: KIRExprID) {
            printInt(call("kk_op_is", [thrown, type]))
        }

        let unsupported = token("kotlin.UnsupportedOperationException")
        let concurrentModification = token("kotlin.ConcurrentModificationException")
        printInt(call("kk_op_eq", [append(root, 17), zero]))
        let stale = call("kk_list_subList", [root, zero, one])
        printInt(call("kk_op_eq", [append(root, 42), zero]))
        reports(append(stale, 100), concurrentModification)
        let live = call("kk_list_subList", [root, zero, one])
        reports(append(live, 100), unsupported)
        let before = call("__kk_wasm_list_modcount", [root])
        _ = call("__kk_builder_list_freeze", [root])
        reports(append(root, 100), unsupported)
        reports(append(live, 100), unsupported)
        reports(append(stale, 100), concurrentModification)
        printInt(call("kk_op_eq", [before, call("__kk_wasm_list_modcount", [root])]))
        printInt(call("__kk_list_size", [root]))
        printInt(call("__kk_list_get", [root, zero]))
        printInt(call("__kk_list_get", [root, one]))
        let two = integer(2), three = integer(3)
        let pairInput = call("kk_array_new", [three])
        for (index, first, second) in [(zero, one, 10), (one, two, 20), (two, one, 30)] {
            let pair = call("__kk_pair_new", [first, integer(Int64(second))])
            _ = call("kk_array_set", [pairInput, index, pair])
        }
        for name in ["__kk_map_of_pairs", "__kk_hash_map_of_pairs", "__kk_linked_hash_map_of_pairs"] {
            let normalized = call(name, [pairInput, three])
            printInt(call("__kk_map_size", [normalized]))
            printInt(call("__kk_map_get", [normalized, one]))
            printInt(call("__kk_map_get", [normalized, two]))
            let iterator = call("__kk_map_iterator", [normalized])
            printInt(call("__kk_map_iterator_next", [iterator]))
            printInt(call("__kk_map_iterator_next", [iterator]))
        }
        let inputKeys = call("kk_array_new", [three])
        let inputValues = call("kk_array_new", [three])
        for (index, key, value) in [(zero, one, 10), (one, two, 20), (two, one, 30)] {
            _ = call("kk_array_set", [inputKeys, index, key])
            _ = call("kk_array_set", [inputValues, index, integer(Int64(value))])
        }
        let directMap = call("__kk_linked_hash_map_of", [inputKeys, inputValues, three])
        printInt(call("__kk_map_size", [directMap]))
        printInt(call("__kk_map_get", [directMap, one]))
        printInt(call("kk_array_get_inbounds", [inputKeys, two]))
        printInt(call("kk_array_get_inbounds", [inputValues, two]))
        _ = call("kk_array_set", [inputKeys, zero, integer(8)])
        _ = call("kk_array_set", [inputValues, zero, integer(999)])
        printInt(call("__kk_map_get", [directMap, one]))
        _ = call("__kk_mutable_map_put", [directMap, one, integer(44)])
        printInt(call("__kk_map_get", [directMap, one]))
        printInt(call("kk_array_get_inbounds", [inputKeys, zero]))
        printInt(call("kk_array_get_inbounds", [inputValues, zero]))
        printInt(call("kk_array_get_inbounds", [inputValues, two]))
        let shorter = call("kk_array_new", [one])
        _ = call("kk_array_set", [shorter, zero, integer(77)])
        let bounded = call("__kk_hash_map_of", [inputKeys, shorter, three])
        printInt(call("__kk_map_size", [bounded]))
        printInt(call("__kk_map_get", [bounded, integer(8)]))
        printInt(call("__kk_map_size", [call("__kk_map_of", [zero, shorter, three])]))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_mutable_list_add"))
        #expect(!names.contains("$stub___kk_wasm_mutable_list_add_storage"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "1", "1", "1", "1", "0", "1", "0", "1",
            "0", "1", "0", "1", "0", "1", "1", "2", "17", "42",
            "2", "30", "20", "1", "2", "2", "30", "20", "1", "2", "2", "30", "20", "1", "2",
            "2", "30", "1", "30", "30", "44", "8", "999", "30", "1", "77", "0", "",
        ].joined(separator: "\n"))
    }

    @Test
    func stableSortChecksFrozenRootAndStaleViewsInEveryMode() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let selector = SymbolID(rawValue: 2)
        let comparison = SymbolID(rawValue: 3)
        let freezeDuringComparison = SymbolID(rawValue: 4)
        let throwDuringSelection = SymbolID(rawValue: 5)
        let closureParam = KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0))
        let firstParam = KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0))
        let secondParam = KIRParameter(symbol: SymbolID(rawValue: 12), type: TypeID(rawValue: 0))
        let first = arena.appendExpr(.symbolRef(firstParam.symbol))
        let second = arena.appendExpr(.symbolRef(secondParam.symbol))
        let identity = makeFunction(symbol: selector, name: "identitySelector", params: [closureParam, firstParam],
                                    body: [.returnValue(first)])
        let difference = arena.appendExpr(.unit)
        let compare = makeFunction(symbol: comparison, name: "compareNumbers",
                                   params: [closureParam, firstParam, secondParam], body: [
            .call(callee: interner.intern("kk_op_sub"), arguments: [first, second], result: difference, canThrow: false),
            .returnValue(difference),
        ])
        let freezeAndCompare = makeFunction(
            symbol: freezeDuringComparison, name: "freezeAndCompareNumbers",
            params: [closureParam, firstParam, secondParam], body: [
                .call(callee: interner.intern("__kk_builder_list_freeze"),
                      arguments: [arena.appendExpr(.symbolRef(closureParam.symbol))], result: nil, canThrow: false),
                .call(callee: interner.intern("kk_op_sub"), arguments: [first, second], result: difference, canThrow: false),
                .returnValue(difference),
            ]
        )
        let selectionError = arena.appendExpr(.unit)
        let throwingSelector = makeFunction(
            symbol: throwDuringSelection, name: "throwingSelector",
            params: [closureParam, firstParam], body: [
                .call(callee: interner.intern("__kk_illegal_state_exception_new"),
                      arguments: [], result: selectionError, canThrow: false),
                .call(callee: interner.intern("__kk_mutable_list_add"),
                      arguments: [arena.appendExpr(.symbolRef(closureParam.symbol)), selectionError],
                      result: nil, canThrow: false),
                .rethrow(value: selectionError),
            ]
        )
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(interner.intern("__kk_println_raw"), call("kk_any_to_string", [value, integer(1)])))
        }
        func token(_ name: String) -> KIRExprID {
            integer(Int64(bitPattern: UInt64(WasmRuntimeHelpers.stableNominalTypeID(name)) << 9 | 6))
        }
        let zero = integer(0), one = integer(1), two = integer(2)
        let comparator = call("__kk_wasm_natural_order", [])
        let selectorValue = call("kk_function_create_1", [arena.appendExpr(.symbolRef(selector)), zero])
        let comparisonValue = call("kk_function_create_2", [arena.appendExpr(.symbolRef(comparison)), zero])
        let modes = [
            ("__kk_wasm_stable_sort_with", [comparator]),
            ("__kk_wasm_stable_sort_by_selector", [selectorValue, zero]),
            ("__kk_wasm_stable_sort_by_comparison", [comparisonValue]),
        ]
        let unsupported = token("kotlin.UnsupportedOperationException")
        let concurrent = token("kotlin.ConcurrentModificationException")
        for (callee, trailing) in modes {
            let list = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
            _ = call("__kk_mutable_list_add", [list, integer(20)])
            _ = call("__kk_mutable_list_add", [list, integer(10)])
            let view = call("kk_list_subList", [list, zero, two])
            let singleton = call("kk_list_subList", [view, zero, one])
            _ = call(callee, [view] + trailing)
            printInt(call("__kk_list_get", [list, zero]))

            _ = call("__kk_mutable_list_set", [list, zero, integer(20)])
            _ = call("__kk_mutable_list_set", [list, one, integer(10)])
            _ = call("__kk_builder_list_freeze", [list])
            let blocked = arena.appendExpr(.unit)
            _ = call(callee, [view] + trailing, thrown: blocked)
            printInt(call("kk_op_is", [blocked, unsupported]))
            printInt(call("__kk_list_get", [list, zero]))
            let singletonThrown = arena.appendExpr(.unit)
            _ = call(callee, [singleton] + trailing, thrown: singletonThrown)
            printInt(call("kk_op_eq", [singletonThrown, zero]))

            let mutable = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
            _ = call("__kk_mutable_list_add", [mutable, integer(2)])
            let stale = call("kk_list_subList", [mutable, zero, one])
            _ = call("__kk_mutable_list_add", [mutable, integer(1)])
            let staleThrown = arena.appendExpr(.unit)
            _ = call(callee, [stale] + trailing, thrown: staleThrown)
            printInt(call("kk_op_is", [staleThrown, concurrent]))
        }
        let changingRoot = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        _ = call("__kk_mutable_list_add", [changingRoot, integer(20)])
        _ = call("__kk_mutable_list_add", [changingRoot, integer(10)])
        let changingView = call("kk_list_subList", [changingRoot, zero, two])
        let freezingComparator = call("kk_function_create_2", [
            arena.appendExpr(.symbolRef(freezeDuringComparison)), changingRoot,
        ])
        let reentrantThrown = arena.appendExpr(.unit)
        _ = call("__kk_wasm_stable_sort_by_comparison", [changingView, freezingComparator], thrown: reentrantThrown)
        printInt(call("kk_op_is", [reentrantThrown, unsupported]))
        printInt(call("__kk_list_get", [changingRoot, zero]))

        for descending in [zero, one] {
            let log = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
            let target = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
            _ = call("__kk_mutable_list_add", [target, integer(20)])
            _ = call("__kk_mutable_list_add", [target, integer(10)])
            let callback = call("kk_function_create_1", [arena.appendExpr(.symbolRef(throwDuringSelection)), log])
            let thrown = arena.appendExpr(.unit)
            _ = call("__kk_wasm_stable_sort_by_selector", [target, callback, descending], thrown: thrown)
            printInt(call("__kk_list_size", [log]))
            printInt(call("kk_op_eq", [thrown, call("__kk_list_get", [log, zero])]))
            printInt(call("kk_op_is", [thrown, token("kotlin.IllegalStateException")]))
            printInt(call("__kk_list_get", [target, zero]))
            printInt(call("__kk_list_get", [target, one]))
        }
        body.append(.returnUnit)

        let declarations = [makeFunction(symbol: main, name: "main", params: [], body: body), identity, compare, freezeAndCompare, throwingSelector]
            .map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let wasm = try emit(module, entry: main)
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == String(repeating: "10\n1\n20\n1\n1\n", count: modes.count) + "1\n20\n" +
                String(repeating: "1\n1\n1\n20\n10\n", count: 2))
    }


    @Test
    func checkedRemoveAtReturnsRemovedElementAndPreservesListViewContracts() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let throwingMapEquals = SymbolID(rawValue: 2)
        let laterMapEquals = SymbolID(rawValue: 3)
        let reentrantMapEquals = SymbolID(rawValue: 4)
        let reentrantSource = SymbolID(rawValue: 30)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, integer(1)])))
        }
        func reports(_ name: String, _ receiver: KIRExprID, _ index: KIRExprID) {
            let thrown = arena.appendExpr(.unit)
            _ = call("__kk_mutable_list_removeAt", [receiver, index], thrown: thrown)
            let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin." + name)
            let token = integer(Int64(bitPattern: UInt64(type) << 9 | 6))
            printInt(call("kk_op_is", [thrown, token]))
        }

        let zero = integer(0)
        let one = integer(1)
        let two = integer(2)
        let list = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        for value: Int64 in [11, 22, 33, 44] {
            _ = call("__kk_mutable_list_add", [list, integer(value)])
        }
        let view = call("kk_list_subList", [list, zero, one])
        reports("IndexOutOfBoundsException", list, integer(-1))
        reports("IndexOutOfBoundsException", list, integer(4))
        reports("UnsupportedOperationException", view, zero)
        let before = call("__kk_wasm_list_modcount", [list])
        printInt(call("__kk_mutable_list_removeAt", [list, one]))
        printInt(call("kk_op_eq", [
            call("__kk_wasm_list_modcount", [list]), call("kk_op_add", [before, one]),
        ]))
        printInt(call("__kk_list_size", [list]))
        printInt(call("__kk_list_get", [list, one]))
        reports("ConcurrentModificationException", view, zero)
        reports("IndexOutOfBoundsException", view, one)
        printInt(call("__kk_mutable_list_removeAt", [list, two]))
        printInt(call("__kk_mutable_list_removeAt", [list, zero]))
        printInt(call("__kk_mutable_list_removeAt", [list, zero]))
        printInt(call("__kk_list_size", [list]))
        reports("IndexOutOfBoundsException", list, zero)
        _ = call("__kk_mutable_list_add", [list, integer(55)])
        let freshView = call("kk_list_subList", [list, zero, one])
        let frozenVersion = call("__kk_wasm_list_modcount", [list])
        _ = call("__kk_builder_list_freeze", [list])
        reports("UnsupportedOperationException", list, zero)
        reports("UnsupportedOperationException", list, integer(-1))
        reports("UnsupportedOperationException", freshView, zero)
        printInt(call("kk_op_eq", [frozenVersion, call("__kk_wasm_list_modcount", [list])]))
        printInt(call("__kk_list_get", [list, zero]))

        let nullable = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        let nilElement = arena.appendExpr(.null)
        let reference = arena.appendExpr(.stringLiteral(interner.intern("pass")))
        _ = call("__kk_mutable_list_add", [nullable, nilElement])
        _ = call("__kk_mutable_list_add", [nullable, reference])
        printInt(call("kk_op_eq", [call("__kk_mutable_list_removeAt", [nullable, zero]), nilElement]))
        body.append(println(printlnRaw, call("__kk_list_get", [nullable, zero])))

        let firstMapKey = call("__kk_illegal_state_exception_new", [])
        let laterMapKey = call("kk_object_new", [two, integer(4243)])
        let checkedKeys = call("kk_array_new", [two])
        let checkedValues = call("kk_array_new", [two])
        _ = call("kk_array_set", [checkedKeys, zero, firstMapKey])
        _ = call("kk_array_set", [checkedKeys, one, laterMapKey])
        _ = call("kk_array_set", [checkedValues, zero, integer(111)])
        _ = call("kk_array_set", [checkedValues, one, integer(222)])
        let checkedMap = call("__kk_hash_map_of", [checkedKeys, checkedValues, two])
        _ = call("kk_object_register_equals_override", [
            firstMapKey, arena.appendExpr(.symbolRef(throwingMapEquals)),
        ])
        _ = call("kk_object_register_equals_override", [
            laterMapKey, arena.appendExpr(.symbolRef(laterMapEquals)),
        ])
        let hitTarget = integer(77), missTarget = integer(88), insertedValue = integer(999)
        for (name, arguments, expected) in [
            ("__kk_map_get", [checkedMap, hitTarget], nilElement),
            ("__kk_map_contains_key", [checkedMap, hitTarget], zero),
            ("__kk_wasm_mutable_map_put_storage", [checkedMap, missTarget, insertedValue], zero),
            ("__kk_mutable_map_remove", [checkedMap, hitTarget], zero),
        ] {
            let exception = arena.appendExpr(.unit)
            let result = call(name, arguments, thrown: exception)
            printInt(call("kk_op_eq", [exception, firstMapKey]))
            printInt(call("kk_op_eq", [result, expected]))
            printInt(call("__kk_map_size", [checkedMap]))
            let values = call("__kk_map_values", [checkedMap])
            printInt(call("__kk_list_get", [values, zero]))
            printInt(call("__kk_list_get", [values, one]))
        }

        // First source entry succeeds; the second get calls the first key's
        // throwing equals. Preserve the committed prefix and exact error.
        let targetMap = call("__kk_hash_map_of", [call("kk_array_new", [zero]), call("kk_array_new", [zero]), zero])
        let sourceFailure = arena.appendExpr(.unit)
        let sourceResult = call("__kk_mutable_map_putAll", [targetMap, checkedMap], thrown: sourceFailure)
        printInt(call("kk_op_eq", [sourceFailure, firstMapKey]))
        printInt(call("kk_op_eq", [sourceResult, zero]))
        printInt(call("__kk_map_size", [targetMap]))
        printInt(call("__kk_list_get", [call("__kk_map_values", [targetMap]), zero]))

        // Destination already has the throwing key from the successful prefix.
        // A failed put must not attempt another source entry.
        let ordinaryKeys = call("kk_array_new", [two])
        let ordinaryValues = call("kk_array_new", [two])
        _ = call("kk_array_set", [ordinaryKeys, zero, integer(51)])
        _ = call("kk_array_set", [ordinaryKeys, one, integer(52)])
        _ = call("kk_array_set", [ordinaryValues, zero, integer(510)])
        _ = call("kk_array_set", [ordinaryValues, one, integer(520)])
        let ordinarySource = call("__kk_hash_map_of", [ordinaryKeys, ordinaryValues, two])
        let targetFailure = arena.appendExpr(.unit)
        let targetResult = call("__kk_mutable_map_putAll", [targetMap, ordinarySource], thrown: targetFailure)
        printInt(call("kk_op_eq", [targetFailure, firstMapKey]))
        printInt(call("kk_op_eq", [targetResult, zero]))
        printInt(call("__kk_map_size", [targetMap]))
        printInt(call("__kk_list_get", [call("__kk_map_values", [targetMap]), zero]))

        // A successful destination comparison grows the source. The next
        // iterator step throws ConcurrentModificationException, not a key.
        body.append(.storeGlobal(value: ordinarySource, symbol: reentrantSource))
        let trigger = call("kk_object_new", [two, integer(4244)])
        let triggerKeys = call("kk_array_new", [one])
        let triggerValues = call("kk_array_new", [one])
        _ = call("kk_array_set", [triggerKeys, zero, trigger])
        _ = call("kk_array_set", [triggerValues, zero, integer(777)])
        let reentrantTarget = call("__kk_hash_map_of", [triggerKeys, triggerValues, one])
        _ = call("kk_object_register_equals_override", [trigger, arena.appendExpr(.symbolRef(reentrantMapEquals))])
        let invalidated = arena.appendExpr(.unit)
        let invalidatedResult = call("__kk_mutable_map_putAll", [reentrantTarget, ordinarySource], thrown: invalidated)
        let concurrentToken = integer(Int64(bitPattern: UInt64(WasmRuntimeHelpers.stableNominalTypeID(
            "kotlin.ConcurrentModificationException")) << 9 | 6))
        printInt(call("kk_op_is", [invalidated, concurrentToken]))
        printInt(call("kk_op_eq", [invalidatedResult, zero]))
        printInt(call("__kk_map_size", [ordinarySource]))
        printInt(call("__kk_map_size", [reentrantTarget]))
        let targetValues = call("__kk_map_values", [reentrantTarget])
        printInt(call("__kk_list_get", [targetValues, zero]))
        printInt(call("__kk_list_get", [targetValues, one]))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let mapEqParameters = [
            KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0)),
            KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0)),
        ]
        let mapEqReceiver = arena.appendExpr(.symbolRef(mapEqParameters[0].symbol))
        let mapEqArgument = arena.appendExpr(.symbolRef(mapEqParameters[1].symbol))
        let firstMapMessage = arena.appendExpr(.stringLiteral(interner.intern("map first equals")))
        let laterMapMessage = arena.appendExpr(.stringLiteral(interner.intern("map later equals")))
        let mapLaterMatch = arena.appendExpr(.unit)
        let firstEquals = arena.appendDecl(.function(makeFunction(
            symbol: throwingMapEquals, name: "throwingMapEquals", params: mapEqParameters,
            body: [println(printlnRaw, firstMapMessage), .rethrow(value: mapEqReceiver)]
        )))
        let laterEquals = arena.appendDecl(.function(makeFunction(
            symbol: laterMapEquals, name: "laterMapEquals", params: mapEqParameters, body: [
                println(printlnRaw, laterMapMessage),
                .call(callee: interner.intern("kk_op_eq"), arguments: [mapEqArgument, integer(77)],
                      result: mapLaterMatch, canThrow: false),
                .returnValue(mapLaterMatch),
            ]
        )))
        let sourceValue = arena.appendExpr(.unit)
        let sourceGlobal = arena.appendDecl(.global(KIRGlobal(symbol: reentrantSource, type: TypeSystem().anyType)))
        let reentrantEquals = arena.appendDecl(.function(makeFunction(
            symbol: reentrantMapEquals, name: "reentrantMapEquals", params: mapEqParameters, body: [
                .loadGlobal(result: sourceValue, symbol: reentrantSource),
                .call(callee: interner.intern("__kk_wasm_mutable_map_put_storage"),
                      arguments: [sourceValue, integer(99), integer(990)], result: nil, canThrow: false),
                .returnValue(integer(0)),
            ]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0),
                                              decls: [sourceGlobal, entry, firstEquals, laterEquals, reentrantEquals])], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_mutable_list_removeAt"))
        #expect(!names.contains("$stub___kk_wasm_mutable_list_remove_at_storage"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "1", "1", "1", "22", "1", "3", "33", "1", "1", "44", "11", "33", "0",
            "1", "1", "1", "1", "1", "55", "1", "pass",
            "map first equals", "1", "1", "2", "111", "222",
            "map first equals", "1", "1", "2", "111", "222",
            "map first equals", "1", "1", "2", "111", "222",
            "map first equals", "1", "1", "2", "111", "222",
            "map first equals", "1", "1", "1", "111",
            "map first equals", "1", "1", "1", "111",
            "1", "1", "3", "2", "777", "510", "",
        ].joined(separator: "\n"))
    }

    @Test
    func checkedClearInvalidatesViewsOnlyWhenABoxedRootChanges() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let throwingEquals = SymbolID(rawValue: 2)
        let laterEquals = SymbolID(rawValue: 3)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, integer(1)])))
        }
        func clear(_ receiver: KIRExprID, reports exception: String? = nil) {
            let thrown = arena.appendExpr(.unit)
            _ = call("__kk_mutable_list_clear_checked", [receiver], thrown: thrown)
            if let exception {
                let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin." + exception)
                let token = integer(Int64(bitPattern: UInt64(type) << 9 | 6))
                printInt(call("kk_op_is", [thrown, token]))
            } else {
                printInt(call("kk_op_eq", [thrown, integer(0)]))
            }
        }

        let zero = integer(0)
        let one = integer(1)
        let list = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        _ = call("__kk_mutable_list_add", [list, integer(17)])
        _ = call("__kk_mutable_list_add", [list, integer(42)])
        let live = call("kk_list_subList", [list, zero, one])
        clear(live, reports: "UnsupportedOperationException")
        printInt(call("__kk_list_get", [live, zero]))
        let before = call("__kk_wasm_list_modcount", [list])

        clear(list)
        printInt(call("__kk_list_size", [list]))
        let changed = call("__kk_wasm_list_modcount", [list])
        printInt(call("kk_op_eq", [changed, call("kk_op_add", [before, one])]))
        clear(live, reports: "ConcurrentModificationException")
        let empty = call("kk_list_subList", [list, zero, zero])
        clear(list)
        printInt(call("kk_op_eq", [changed, call("__kk_wasm_list_modcount", [list])]))
        printInt(call("__kk_list_size", [empty]))

        _ = call("__kk_mutable_list_add", [list, integer(55)])
        let frozenView = call("kk_list_subList", [list, zero, one])
        _ = call("__kk_builder_list_freeze", [list])
        let frozenVersion = call("__kk_wasm_list_modcount", [list])
        clear(list, reports: "UnsupportedOperationException")
        clear(frozenView, reports: "UnsupportedOperationException")
        clear(live, reports: "UnsupportedOperationException")
        printInt(call("kk_op_eq", [frozenVersion, call("__kk_wasm_list_modcount", [list])]))
        printInt(call("__kk_list_size", [list]))
        printInt(call("__kk_list_get", [list, zero]))
        // Register overrides after construction so the membership call is the first throwing comparison.
        let first = call("__kk_illegal_state_exception_new", [])
        let later = call("kk_object_new", [integer(2), integer(4244)])
        let two = integer(2)
        let elements = call("kk_array_new", [two])
        _ = call("kk_array_set", [elements, zero, first])
        _ = call("kk_array_set", [elements, one, later])
        let set = call("__kk_hash_set_of", [elements, two])
        let keys = call("kk_array_new", [two])
        _ = call("kk_array_set", [keys, zero, integer(11)])
        _ = call("kk_array_set", [keys, one, integer(22)])
        let map = call("__kk_hash_map_of", [keys, elements, two])
        _ = call("kk_object_register_equals_override", [first, arena.appendExpr(.symbolRef(throwingEquals))])
        _ = call("kk_object_register_equals_override", [later, arena.appendExpr(.symbolRef(laterEquals))])
        for (name, collection) in [("__kk_set_contains", set), ("__kk_map_contains_value", map)] {
            let exception = arena.appendExpr(.unit)
            let result = call(name, [collection, integer(77)], thrown: exception)
            printInt(call("kk_op_eq", [exception, first]))
            printInt(call("kk_op_eq", [result, zero]))
        }
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let parameters = [
            KIRParameter(symbol: SymbolID(rawValue: 10), type: TypeID(rawValue: 0)),
            KIRParameter(symbol: SymbolID(rawValue: 11), type: TypeID(rawValue: 0)),
        ]
        let receiver = arena.appendExpr(.symbolRef(parameters[0].symbol))
        let firstMessage = arena.appendExpr(.stringLiteral(interner.intern("membership first equals")))
        let laterMessage = arena.appendExpr(.stringLiteral(interner.intern("membership later equals")))
        let firstDecl = arena.appendDecl(.function(makeFunction(
            symbol: throwingEquals, name: "throwingMembershipEquals", params: parameters,
            body: [println(printlnRaw, firstMessage), .rethrow(value: receiver)]
        )))
        let laterDecl = arena.appendDecl(.function(makeFunction(
            symbol: laterEquals, name: "laterMembershipEquals", params: parameters,
            body: [println(printlnRaw, laterMessage), .returnValue(one)]
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry, firstDecl, laterDecl])], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_mutable_list_clear_checked"))
        #expect(!names.contains("$stub___kk_wasm_mutable_list_clear_storage"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "1", "17", "1", "0", "1", "1", "1", "1", "0", "1", "1", "1", "1", "1", "55",
            "membership first equals", "1", "1", "membership first equals", "1", "1", "",
        ].joined(separator: "\n"))
    }

    @Test
    func containsAllStopsAtFirstIteratorFailure() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let stage = SymbolID(rawValue: 30), iterator = SymbolID(rawValue: 31)
        let firstError = SymbolID(rawValue: 34), lastError = SymbolID(rawValue: 35)
        let counts = (0..<3).map { SymbolID(rawValue: Int32(40 + $0)) }
        var declarations = ([stage, iterator, firstError, lastError] + counts)
            .map { arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type))) }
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
        func callback(_ index: Int, _ name: String, _ success: (inout [KIRInstruction]) -> Void) {
            var body: [KIRInstruction] = []
            let previous = arena.appendExpr(.unit), currentStage = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previous, symbol: counts[index]))
            let count = call("kk_op_add", [previous, int(1)], &body)
            body.append(.storeGlobal(value: count, symbol: counts[index]))
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index + 1)), target: 10))
            if index != 0 {
                body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index + 4)), target: 12))
                body.append(.jump(13))
                body.append(.label(12))
                body.append(.jumpIfEqual(lhs: count, rhs: int(2), target: 10))
                body.append(.label(13))
            }
            success(&body)
            body.append(.label(10))
            let error = call("__kk_illegal_state_exception_new", [], &body)
            let previousError = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previousError, symbol: firstError))
            body.append(.jumpIfEqual(lhs: previousError, rhs: int(0), target: 11))
            body.append(.rethrow(value: error))
            body.append(.label(11))
            body.append(.storeGlobal(value: error, symbol: firstError))
            body.append(.rethrow(value: error))
            function(Int32(index + 1), name, [parameter], body)
        }
        callback(0, "factory") { body in
            let result = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: result, symbol: iterator))
            body.append(.returnValue(result))
        }
        callback(1, "hasNext") { body in
            let count = arena.appendExpr(.unit), currentStage = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: counts[2]))
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(13), target: 20))
            let has = call("kk_op_lt", [count, int(3)], &body)
            body.append(.returnValue(has))
            body.append(.label(20))
            body.append(.returnValue(int(0)))
        }
        callback(2, "next") { body in
            let result = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: result, symbol: counts[2]))
            body.append(.returnValue(result))
        }
        let stageExpr = arena.appendExpr(.symbolRef(parameter.symbol))
        var body: [KIRInstruction] = [
            .constValue(result: stageExpr, value: .symbolRef(parameter.symbol)),
            .storeGlobal(value: stageExpr, symbol: stage),
        ]
        for global in counts + [firstError, lastError] {
            body.append(.storeGlobal(value: int(0), symbol: global))
        }
        let source = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Source"))], &body)
        let it = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Iterator"))], &body)
        body.append(.storeGlobal(value: it, symbol: iterator))
        for (value, name, methods) in [
            (source, "kotlin.collections.Iterable", [(0, 1)]),
            (it, "kotlin.collections.Iterator", [(0, 2), (1, 3)]),
        ] as [(KIRExprID, String, [(Int64, Int32)])] {
            _ = call("kk_object_register_itable_iface", [value, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0)], &body)
            for (slot, id) in methods {
                _ = call("kk_object_register_itable_method", [value, int(0), int(slot),
                    arena.appendExpr(.symbolRef(SymbolID(rawValue: id)))], &body)
            }
        }
        let array = call("kk_array_new", [int(0)], &body)
        let destination = call("__kk_array_list_of", [array, int(0)], &body)
        _ = call("__kk_mutable_list_add", [destination, int(1)], &body)
        body.append(.jumpIfEqual(lhs: stageExpr, rhs: int(12), target: 30))
        _ = call("__kk_mutable_list_add", [destination, int(2)], &body)
        _ = call("__kk_mutable_list_add", [destination, int(3)], &body)
        body.append(.label(30))
        let thrown = arena.appendExpr(.unit)
        let result = call("__kk_wasm_contains_all", [destination, source], &body, thrown: thrown)
        body.append(.storeGlobal(value: thrown, symbol: lastError))
        body.append(.returnValue(result))
        function(4, "probe", [parameter], body)
        for (index, global) in (counts + [firstError, lastError]).enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(10 + index), "state\(index)", [], [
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
        const expected = {
            0: [true, 1, 4, 3], 1: [false, 1, 0, 0], 2: [false, 1, 1, 0],
            3: [false, 1, 1, 1], 5: [false, 1, 2, 1], 6: [false, 1, 2, 2],
            12: [false, 1, 2, 2], 13: [true, 1, 1, 0],
        };
        for (const stage of [0,1,2,3,5,6,12,13]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e.probe(BigInt(stage));
            assert.equal(result, expected[stage][0] ? 1n : 0n);
            assert.deepEqual([e.state0(), e.state1(), e.state2()].map(Number), expected[stage].slice(1));
            if (stage > 0 && stage < 12) {
                assert.notEqual(e.state3(), 0n);
                assert.equal(e.state4(), e.state3());
            } else {
                assert.equal(e.state3(), 0n);
                assert.equal(e.state4(), 0n);
            }
        }
        console.log("8 containsAll iterator cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "8 containsAll iterator cases\n")
    }

    @Test
    func indexedAddGrowsAndShiftsBoxedRootWithoutChangingViewPolicy() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)])))
        }
        func insert(_ receiver: KIRExprID, index: Int64, value: KIRExprID) -> (result: KIRExprID, thrown: KIRExprID) {
            let thrown = arena.appendExpr(.unit)
            return (call("__kk_mutable_list_add_at", [receiver, int(index), value], thrown: thrown), thrown)
        }
        func reports(_ thrown: KIRExprID, _ name: String) {
            let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin." + name)
            let token = int(Int64(bitPattern: UInt64(type) << 9 | 6))
            printInt(call("kk_op_is", [thrown, token]))
        }

        let zero = int(0)
        let one = int(1)
        let root = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        let initial = insert(root, index: 0, value: int(10))
        printInt(initial.result)
        printInt(call("kk_op_eq", [initial.thrown, zero]))
        _ = insert(root, index: 1, value: int(30))
        _ = insert(root, index: 1, value: int(20))
        _ = insert(root, index: 0, value: int(5))
        for (offset, value) in [40, 50, 60, 70].enumerated() {
            _ = insert(root, index: Int64(offset + 4), value: int(Int64(value)))
        }
        let live = call("kk_list_subList", [root, zero, one])
        let beforeGrowth = call("__kk_wasm_list_modcount", [root])
        _ = insert(root, index: 1, value: int(7))
        let afterGrowth = call("__kk_wasm_list_modcount", [root])
        printInt(call("kk_op_eq", [afterGrowth, call("kk_op_add", [beforeGrowth, one])]))
        printInt(call("__kk_list_size", [root]))
        for index in 0..<9 {
            printInt(call("__kk_list_get", [root, int(Int64(index))]))
        }
        reports(insert(live, index: 0, value: int(99)).thrown, "ConcurrentModificationException")
        let fresh = call("kk_list_subList", [root, zero, one])
        reports(insert(fresh, index: 0, value: int(99)).thrown, "UnsupportedOperationException")
        for invalid: Int64 in [-1, 10] {
            let thrown = insert(root, index: invalid, value: int(99)).thrown
            reports(thrown, "IndexOutOfBoundsException")
            body.append(println(printlnRaw, call("__kk_throwable_message", [thrown])))
        }
        printInt(call("kk_op_eq", [afterGrowth, call("__kk_wasm_list_modcount", [root])]))
        _ = call("__kk_builder_list_freeze", [root])
        reports(insert(root, index: -1, value: int(99)).thrown, "UnsupportedOperationException")
        reports(insert(fresh, index: 0, value: int(99)).thrown, "UnsupportedOperationException")
        printInt(call("__kk_list_get", [root, zero]))

        let nullable = call("__kk_array_list_of", [call("kk_array_new", [zero]), zero])
        let null = arena.appendExpr(.null)
        _ = insert(nullable, index: 0, value: null)
        _ = insert(nullable, index: 0, value: arena.appendExpr(.stringLiteral(interner.intern("kept"))))
        printInt(call("kk_op_eq", [call("__kk_list_get", [nullable, one]), null]))
        body.append(println(printlnRaw, call("__kk_list_get", [nullable, zero])))

        // Map builders freeze the same storage; an escaped mutable alias
        // must reject clear without changing contents or iterator epoch.
        func map() -> KIRExprID {
            let keys = call("kk_array_new", [one])
            let values = call("kk_array_new", [one])
            _ = call("kk_array_set", [keys, zero, int(7)])
            _ = call("kk_array_set", [values, zero, int(42)])
            return call("__kk_hash_map_of", [keys, values, one])
        }
        let mutableMap = map()
        let mutableThrown = arena.appendExpr(.unit)
        _ = call("__kk_mutable_map_clear", [mutableMap], thrown: mutableThrown)
        printInt(call("kk_op_eq", [mutableThrown, zero]))
        printInt(call("__kk_map_size", [mutableMap]))

        let frozenMap = map()
        _ = call("__kk_map_freeze", [frozenMap])
        let mapIterator = call("__kk_mutable_map_iterator", [frozenMap])
        let frozenThrown = arena.appendExpr(.unit)
        _ = call("__kk_mutable_map_clear", [frozenMap], thrown: frozenThrown)
        reports(frozenThrown, "UnsupportedOperationException")
        printInt(call("__kk_map_size", [frozenMap]))
        printInt(call("__kk_map_get", [frozenMap, int(7)]))
        printInt(call("__kk_mutable_map_iterator_hasNext", [mapIterator]))
        let iteratorThrown = arena.appendExpr(.unit)
        _ = call("__kk_mutable_map_iterator_next", [mapIterator], thrown: iteratorThrown)
        printInt(call("kk_op_eq", [iteratorThrown, zero]))
        body.append(.returnUnit)

        let entry = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [entry])], arena: arena)
        let wasm = try emit(module, entry: main)
        let names = String(decoding: wasm, as: UTF8.self)
        #expect(!names.contains("$stub___kk_mutable_list_add_at"))
        #expect(!names.contains("$stub___kk_wasm_mutable_list_add_at_storage"))
        let output = try runUnderNode(wasm)
        let result = try #require(output)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == [
            "0", "1", "1", "9", "5", "7", "10", "20", "30", "40", "50", "60", "70", "1", "1",
            "1", "Index: -1, Size: 9", "1", "Index: 10, Size: 9", "1", "1", "1", "5", "1", "kept", "1", "0", "1", "1", "42", "1", "1", "",
        ].joined(separator: "\n"))
    }
    @Test
    func checkedAddAllSnapshotsAliasesAndCommitsRootsOnlyAfterReading() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let sourceOverride = SymbolID(rawValue: 2)
        let iterate = SymbolID(rawValue: 3)
        let hasNext = SymbolID(rawValue: 4)
        let next = SymbolID(rawValue: 5)
        let iteratorGlobal = SymbolID(rawValue: 6)
        let seen = SymbolID(rawValue: 7)
        let printlnRaw = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func printInt(_ value: KIRExprID) {
            body.append(println(printlnRaw, call("kk_any_to_string", [value, int(1)])))
        }
        func newList(_ values: [KIRExprID]) -> KIRExprID {
            let list = call("__kk_array_list_of", [call("kk_array_new", [int(0)]), int(0)])
            for value in values { _ = call("__kk_mutable_list_add", [list, value]) }
            return list
        }
        func addAll(_ dest: KIRExprID, _ src: KIRExprID) -> (returned: KIRExprID, thrown: KIRExprID) {
            let error = arena.appendExpr(.unit)
            return (call("__kk_mutable_list_addAll_checked", [dest, src], thrown: error), error)
        }
        func isError(_ error: KIRExprID, _ name: String) {
            let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin." + name)
            let token = int(Int64(bitPattern: UInt64(type) << 9 | 6))
            printInt(call("kk_op_is", [error, token]))
        }

        let null = arena.appendExpr(.null)
        let one = int(1)
        let root = newList([one, null, int(3), int(4), int(5)])
        let alias = call("kk_list_subList", [root, one, int(3)])
        let before = call("__kk_wasm_list_modcount", [root])
        printInt(addAll(root, alias).returned)
        printInt(call("kk_op_eq", [
            call("__kk_wasm_list_modcount", [root]), call("kk_op_add", [before, one]),
        ]))
        isError(addAll(root, alias).thrown, "ConcurrentModificationException")
        printInt(addAll(root, root).returned)
        printInt(call("__kk_list_size", [root]))
        printInt(call("kk_op_eq", [call("__kk_list_get", [root, int(12)]), null]))
        printInt(call("__kk_list_get", [root, int(13)]))

        let empty = newList([])
        let view = call("kk_list_subList", [root, int(0), one])
        printInt(addAll(root, empty).returned)
        isError(addAll(root, view).thrown, "ConcurrentModificationException")
        let fresh = call("kk_list_subList", [root, int(0), one])
        isError(addAll(fresh, root).thrown, "UnsupportedOperationException")
        _ = call("__kk_builder_list_freeze", [root])
        isError(addAll(root, empty).thrown, "UnsupportedOperationException")
        printInt(call("__kk_list_size", [root]))

        func register(_ object: KIRExprID, _ name: String, _ methods: [(Int64, SymbolID)]) {
            _ = call("kk_object_register_itable_iface", [
                object, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0),
            ])
            for (slot, fn) in methods {
                _ = call("kk_object_register_itable_method", [object, int(0), int(slot), arena.appendExpr(.symbolRef(fn))])
            }
        }
        func object(_ name: String) -> KIRExprID {
            call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID(name))])
        }
        let customDestination = object("test.CustomDestination")
        register(customDestination, "kotlin.collections.MutableList", [(4, sourceOverride)])
        printInt(addAll(customDestination, empty).returned)

        let customSource = object("test.CustomSource")
        let customIterator = object("test.CustomIterator")
        body.append(.storeGlobal(value: customIterator, symbol: iteratorGlobal))
        register(customSource, "kotlin.collections.Iterable", [(0, iterate)])
        register(customIterator, "kotlin.collections.Iterator", [(0, hasNext), (1, next)])
        let beforeException = newList([int(50)])
        let unchanged = call("__kk_wasm_list_modcount", [beforeException])
        isError(addAll(beforeException, customSource).thrown, "IllegalStateException")
        printInt(call("__kk_list_size", [beforeException]))
        printInt(call("__kk_list_get", [beforeException, int(0)]))
        printInt(call("kk_op_eq", [unchanged, call("__kk_wasm_list_modcount", [beforeException])]))

        // Both direct storage and the public dispatcher must propagate a
        // nominal exception, not the scalar pending-throw marker.
        let keys = call("kk_array_new", [one])
        let values = call("kk_array_new", [one])
        _ = call("kk_array_set", [keys, int(0), int(7)])
        _ = call("kk_array_set", [values, int(0), int(42)])
        let frozenMap = call("__kk_hash_map_of", [keys, values, one])
        _ = call("__kk_map_freeze", [frozenMap])
        let mapIterator = call("__kk_mutable_map_iterator", [frozenMap])
        for (name, args) in [
            ("__kk_wasm_mutable_map_put_storage", [frozenMap, int(7), int(9)]),
            ("__kk_mutable_map_put", [frozenMap, int(8), int(9)]),
            ("__kk_mutable_map_remove", [frozenMap, int(7)]),
            ("__kk_mutable_map_remove", [frozenMap, int(8)]),
        ] {
            let thrown = arena.appendExpr(.unit)
            _ = call(name, args, thrown: thrown)
            isError(thrown, "UnsupportedOperationException")
        }
        printInt(call("__kk_map_size", [frozenMap]))
        printInt(call("__kk_map_get", [frozenMap, int(7)]))
        let iteratorError = arena.appendExpr(.unit)
        _ = call("__kk_mutable_map_iterator_next", [mapIterator], thrown: iteratorError)
        printInt(call("kk_op_eq", [iteratorError, int(0)]))
        body.append(.returnUnit)

        func function(_ symbol: SymbolID, _ name: String, _ arity: Int, _ body: [KIRInstruction]) -> KIRDeclID {
            let params = (0..<arity).map {
                KIRParameter(symbol: SymbolID(rawValue: 100 + Int32($0)), type: TypeID(rawValue: 0))
            }
            return arena.appendDecl(.function(makeFunction(symbol: symbol, name: name, params: params, body: body)))
        }
        let iteratorValue = arena.appendExpr(.unit)
        let alreadySeen = arena.appendExpr(.unit)
        let error = arena.appendExpr(.unit)
        let type = TypeSystem().anyType
        let decls = [
            function(main, "main", 0, body),
            arena.appendDecl(.global(KIRGlobal(symbol: iteratorGlobal, type: type))),
            arena.appendDecl(.global(KIRGlobal(symbol: seen, type: type))),
            function(sourceOverride, "sourceAddAll", 2, [.returnValue(one)]),
            function(iterate, "sourceIterator", 1, [.loadGlobal(result: iteratorValue, symbol: iteratorGlobal),
                                                   .returnValue(iteratorValue)]),
            function(hasNext, "sourceHasNext", 1, [.returnValue(one)]),
            function(next, "sourceNext", 1, [
                .loadGlobal(result: alreadySeen, symbol: seen),
                .jumpIfEqual(lhs: alreadySeen, rhs: one, target: 20),
                .storeGlobal(value: one, symbol: seen),
                .returnValue(int(71)),
                .label(20),
                .call(callee: interner.intern("__kk_illegal_state_exception_new"), arguments: [],
                      result: error, canThrow: false),
                .rethrow(value: error),
            ]),
        ]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: decls)], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let run = try runUnderNode(wasm.bytes)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == ["1", "1", "1", "1", "14", "1", "3", "0", "1", "1", "1", "14", "1", "1", "1", "50", "1", "1", "1", "1", "1", "1", "42", "1", ""]
            .joined(separator: "\n"))
    }

    @Test
    func indexedAddAllSnapshotsAliasesAndShiftsTheLiveRootTailOnce() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let override = SymbolID(rawValue: 2)
        let rawPrint = interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], thrown: KIRExprID? = nil) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result,
                              canThrow: thrown != nil, thrownResult: thrown))
            return result
        }
        func report(_ value: KIRExprID) {
            body.append(println(rawPrint, call("kk_any_to_string", [value, int(1)])))
        }
        func list(_ values: [KIRExprID]) -> KIRExprID {
            let root = call("__kk_array_list_of", [call("kk_array_new", [int(0)]), int(0)])
            for value in values { _ = call("__kk_mutable_list_add", [root, value]) }
            return root
        }
        func insert(_ root: KIRExprID, _ index: KIRExprID, _ source: KIRExprID) -> (KIRExprID, KIRExprID) {
            let thrown = arena.appendExpr(.unit)
            return (call("__kk_mutable_list_addAll_at", [root, index, source], thrown: thrown), thrown)
        }
        func typed(_ thrown: KIRExprID, _ name: String) {
            let type = WasmRuntimeHelpers.stableNominalTypeID("kotlin." + name)
            report(call("kk_op_is", [thrown, int(Int64(bitPattern: UInt64(type) << 9 | 6))]))
        }

        let zero = int(0), one = int(1)
        let null = arena.appendExpr(.null)
        let root = list([one, null, int(3), int(4)])
        // In-capacity first insertion, then alias snapshot and middle shift.
        report(insert(root, zero, list([int(9)])).0)
        let alias = call("kk_list_subList", [root, zero, int(2)])
        let initialEpoch = call("__kk_wasm_list_modcount", [root])
        report(insert(root, int(2), alias).0)
        report(call("kk_op_eq", [call("__kk_wasm_list_modcount", [root]),
                                 call("kk_op_add", [initialEpoch, one])]))
        let invalid = insert(root, int(-1), alias).1
        typed(invalid, "IndexOutOfBoundsException")
        body.append(println(rawPrint, call("__kk_throwable_message", [invalid])))
        typed(insert(root, zero, alias).1, "ConcurrentModificationException")
        report(insert(root, int(7), list([int(8), int(7)])).0)
        // Growing and aliasing the entire backing must still insert one copy.
        report(insert(root, one, root).0)
        report(call("__kk_list_size", [root]))
        report(call("__kk_list_get", [root, int(8)]))
        report(call("kk_op_eq", [call("__kk_list_get", [root, int(13)]), null]))
        report(call("__kk_list_get", [root, int(17)]))

        let view = call("kk_list_subList", [root, zero, one])
        report(insert(root, zero, list([])).0)
        typed(insert(root, zero, view).1, "ConcurrentModificationException")
        let fresh = call("kk_list_subList", [root, zero, one])
        typed(insert(fresh, zero, list([int(88)])).1, "UnsupportedOperationException")
        _ = call("__kk_builder_list_freeze", [root])
        typed(insert(root, int(-1), list([])).1, "UnsupportedOperationException")

        let custom = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.BulkList"))])
        _ = call("kk_object_register_itable_iface", [
            custom, int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.MutableList")), zero,
        ])
        _ = call("kk_object_register_itable_method", [custom, zero, int(5), arena.appendExpr(.symbolRef(override))])
        report(insert(custom, zero, list([])).0)

        // The Set factory's read-only flag is consumed by all raw mutation
        // helpers, including no-op operations and empty collection clear.
        let setArray = call("kk_array_new", [one])
        _ = call("kk_array_set", [setArray, zero, int(7)])
        let frozenSet = call("__kk_set_of", [setArray, one])
        let emptySet = call("__kk_set_of", [zero, zero])
        let mutableSet = call("__kk_hash_set_of", [setArray, one])
        for (name, args) in [
            ("__kk_mutable_set_add", [frozenSet, int(8)]),
            ("__kk_mutable_set_add", [frozenSet, int(7)]),
            ("__kk_mutable_set_remove", [frozenSet, int(7)]),
            ("__kk_mutable_set_remove", [frozenSet, int(8)]),
            ("__kk_mutable_set_clear", [frozenSet]),
            ("__kk_mutable_set_clear", [emptySet]),
        ] {
            let thrown = arena.appendExpr(.unit)
            let result = call(name, args, thrown: thrown)
            typed(thrown, "UnsupportedOperationException")
            report(call("kk_op_eq", [result, zero]))
        }
        report(call("__kk_set_size", [frozenSet]))
        report(call("__kk_set_contains", [frozenSet, int(7)]))
        report(call("__kk_set_size", [emptySet]))
        for (name, args) in [
            ("__kk_mutable_set_add", [mutableSet, int(8)]),
            ("__kk_mutable_set_remove", [mutableSet, int(7)]),
            ("__kk_mutable_set_clear", [mutableSet]),
        ] {
            let thrown = arena.appendExpr(.unit)
            report(call(name, args, thrown: thrown))
            report(call("kk_op_eq", [thrown, zero]))
        }
        report(call("__kk_set_size", [mutableSet]))

        // Iterable conversion builds its Set before publishing the final flags.
        let source = list([int(7), int(8), int(7)])
        for helper in ["__kk_wasm_iterable_to_set", "__kk_wasm_iterable_to_mutable_set",
                       "__kk_wasm_iterable_to_hash_set"] {
            let buildThrown = arena.appendExpr(.unit)
            let collected = call(helper, [source], thrown: buildThrown)
            report(call("kk_op_eq", [buildThrown, zero]))
            report(call("__kk_set_size", [collected]))
            report(call("__kk_set_contains", [collected, int(7)]))
            report(call("__kk_set_contains", [collected, int(8)]))
            let addThrown = arena.appendExpr(.unit)
            let added = call("__kk_mutable_set_add", [collected, int(9)], thrown: addThrown)
            if helper == "__kk_wasm_iterable_to_set" {
                typed(addThrown, "UnsupportedOperationException")
                report(call("kk_op_eq", [added, zero]))
            } else {
                report(call("kk_op_eq", [addThrown, zero]))
                report(added)
            }
            report(call("__kk_set_size", [collected]))
        }
        body.append(.returnUnit)

        let params = (0..<3).map {
            KIRParameter(symbol: SymbolID(rawValue: 100 + Int32($0)), type: TypeID(rawValue: 0))
        }
        let own = makeFunction(symbol: override, name: "sourceIndexedAddAll", params: params, body: [.returnValue(one)])
        let entry = makeFunction(symbol: main, name: "main", params: [], body: body)
        let decls = [entry, own].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: decls)], arena: arena)
        let wasm = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: main,
            target: .wasmWASI, diagnostics: nil
        )
        try #require(wasm.stubbedCallees.isEmpty)
        let run = try runUnderNode(wasm.bytes)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == [
            "1", "1", "1", "1", "Index: -1, Size: 7", "1", "1", "1",
            "18", "8", "1", "7", "0", "1", "1", "1", "1",
            "1", "1", "1", "1", "1", "1", "1", "1", "1", "1", "1", "1",
            "1", "1", "0", "1", "1", "1", "1", "0", "1", "0",
            "1", "2", "1", "1", "1", "1", "2",
            "1", "2", "1", "1", "1", "1", "3",
            "1", "2", "1", "1", "1", "1", "3", "",
        ].joined(separator: "\n"))
    }

    @Test
    func iterableCollectHelpersStopOnOuterOrSecondaryIteratorFailure() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        let stage = SymbolID(rawValue: 30)
        let outerIterator = SymbolID(rawValue: 31)
        let innerIterator = SymbolID(rawValue: 32)
        let innerSource = SymbolID(rawValue: 33)
        let firstError = SymbolID(rawValue: 34)
        let lastError = SymbolID(rawValue: 35)
        let mode = SymbolID(rawValue: 36)
        let counts = (0..<6).map { SymbolID(rawValue: Int32(40 + $0)) }
        var declarations = ([stage, outerIterator, innerIterator, innerSource, firstError, lastError, mode] + counts)
            .map { arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type))) }
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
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
        func register(_ value: KIRExprID, _ name: String, _ methods: [(Int64, Int32)],
                      _ body: inout [KIRInstruction]) {
            _ = call("kk_object_register_itable_iface",
                     [value, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0)], &body)
            for (slot, id) in methods {
                _ = call("kk_object_register_itable_method", [
                    value, int(0), int(slot), arena.appendExpr(.symbolRef(SymbolID(rawValue: id))),
                ], &body)
            }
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
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(index < 3 ? index + 1 : index + 4)), target: 10))
            let secondStages = [1: 5, 2: 6, 4: 10, 5: 11]
            if let second = secondStages[index] {
                body.append(.jumpIfEqual(lhs: currentStage, rhs: int(Int64(second)), target: 12))
                body.append(.jump(13))
                body.append(.label(12))
                body.append(.jumpIfEqual(lhs: next, rhs: int(2), target: 10))
                body.append(.label(13))
            }
            success(&body)
            body.append(.label(10))
            let error = call("__kk_illegal_state_exception_new", [], &body)
            let previousError = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previousError, symbol: firstError))
            body.append(.jumpIfEqual(lhs: previousError, rhs: int(0), target: 11))
            body.append(.rethrow(value: error))
            body.append(.label(11))
            body.append(.storeGlobal(value: error, symbol: firstError))
            body.append(.rethrow(value: error))
            function(Int32(index + 1), name, [parameter], body)
        }
        callback(0, "outerFactory") { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: outerIterator))
            body.append(.returnValue(value))
        }
        callback(1, "outerHasNext") { body in
            let count = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: counts[2]))
            let currentStage = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(12), target: 20))
            let has = call("kk_op_lt", [count, int(3)], &body)
            body.append(.returnValue(has))
            body.append(.label(20))
            body.append(.returnValue(int(0)))
        }
        callback(2, "outerNext") { body in
            let currentMode = arena.appendExpr(.unit)
            let count = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: currentMode, symbol: mode))
            body.append(.loadGlobal(result: count, symbol: counts[2]))
            body.append(.jumpIfEqual(lhs: currentMode, rhs: int(8), target: 20))
            body.append(.jumpIfEqual(lhs: currentMode, rhs: int(12), target: 21))
            body.append(.returnValue(count))
            body.append(.label(20))
            let nested = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: nested, symbol: innerSource))
            body.append(.returnValue(nested))
            body.append(.label(21))
            let second = call("kk_op_add", [count, int(10)], &body)
            let pair = call("__kk_pair_new", [count, second], &body)
            body.append(.returnValue(pair))
        }
        callback(3, "innerFactory") { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: innerIterator))
            body.append(.returnValue(value))
        }
        callback(4, "innerHasNext") { body in
            let count = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: counts[5]))
            let has = call("kk_op_lt", [count, int(3)], &body)
            body.append(.returnValue(has))
        }
        callback(5, "innerNext") { body in
            let count = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: counts[5]))
            let value = call("kk_op_add", [count, int(10)], &body)
            body.append(.returnValue(value))
        }
        let selectorArg = arena.appendExpr(.symbolRef(parameter.symbol))
        function(7, "selector", [parameter], [
            .constValue(result: selectorArg, value: .symbolRef(parameter.symbol)),
            .returnValue(selectorArg),
        ])
        let lhs = SymbolID(rawValue: 101)
        let rhs = SymbolID(rawValue: 102)
        let lhsExpr = arena.appendExpr(.symbolRef(lhs))
        let rhsExpr = arena.appendExpr(.symbolRef(rhs))
        var comparatorBody: [KIRInstruction] = [
            .constValue(result: lhsExpr, value: .symbolRef(lhs)),
            .constValue(result: rhsExpr, value: .symbolRef(rhs)),
        ]
        let difference = call("kk_op_sub", [lhsExpr, rhsExpr], &comparatorBody)
        comparatorBody.append(.returnValue(difference))
        function(8, "compare", [
            parameter, KIRParameter(symbol: lhs, type: type), KIRParameter(symbol: rhs, type: type),
        ], comparatorBody)
        let names = [
            "to_mutable_list", "to_mutable_set", "to_hash_set", "to_set", "take", "drop",
            "reversed", "distinct", "flatten", "filter_not_null", "zip_with_next", "with_index",
            "unzip", "chunked", "zip", "sorted", "sorted_desc", "sorted_with", "sorted_by", "sorted_by_desc",
        ]
        for (index, name) in names.enumerated() {
            let stageParam = SymbolID(rawValue: 103)
            let stageExpr = arena.appendExpr(.symbolRef(stageParam))
            var body: [KIRInstruction] = [
                .constValue(result: stageExpr, value: .symbolRef(stageParam)),
                .storeGlobal(value: stageExpr, symbol: stage),
                .storeGlobal(value: int(Int64(index)), symbol: mode),
            ]
            for global in counts + [firstError, lastError] {
                body.append(.storeGlobal(value: int(0), symbol: global))
            }
            func object(_ name: String) -> KIRExprID {
                call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID(name))], &body)
            }
            let source = object("test.Outer")
            let it = object("test.OuterIterator")
            let inner = object("test.Inner")
            let it2 = object("test.InnerIterator")
            body.append(.storeGlobal(value: it, symbol: outerIterator))
            body.append(.storeGlobal(value: it2, symbol: innerIterator))
            body.append(.storeGlobal(value: inner, symbol: innerSource))
            register(source, "kotlin.collections.Iterable", [(0, 1)], &body)
            register(it, "kotlin.collections.Iterator", [(0, 2), (1, 3)], &body)
            register(inner, "kotlin.collections.Iterable", [(0, 4)], &body)
            register(it2, "kotlin.collections.Iterator", [(0, 5), (1, 6)], &body)
            var arguments = [source]
            switch index {
            case 4:
                let size = arena.appendExpr(.symbolRef(SymbolID(rawValue: 104)))
                body.append(.constValue(result: size, value: .symbolRef(SymbolID(rawValue: 104))))
                arguments.append(size)
            case 5:
                let size = arena.appendExpr(.symbolRef(SymbolID(rawValue: 104)))
                body.append(.constValue(result: size, value: .symbolRef(SymbolID(rawValue: 104))))
                arguments.append(size)
            case 13:
                let size = arena.appendExpr(.symbolRef(SymbolID(rawValue: 104)))
                body.append(.constValue(result: size, value: .symbolRef(SymbolID(rawValue: 104))))
                arguments.append(size)
            case 14: arguments.append(inner)
            case 17:
                let comparator = object("test.Comparator")
                register(comparator, "kotlin.Comparator", [(0, 8)], &body)
                arguments.append(comparator)
            case 18, 19: arguments.append(arena.appendExpr(.symbolRef(SymbolID(rawValue: 7))))
            default: break
            }
            let thrown = arena.appendExpr(.unit)
            let result = call("__kk_wasm_iterable_" + name, arguments, &body, thrown: thrown)
            body.append(.storeGlobal(value: thrown, symbol: lastError))
            body.append(.returnValue(result))
            let parameters = [KIRParameter(symbol: stageParam, type: type)]
                + ((index == 4 || index == 5 || index == 13) ? [KIRParameter(symbol: SymbolID(rawValue: 104), type: type)] : [])
            function(Int32(10 + index), "probe\(index)", parameters, body)
        }
        for (index, global) in (counts + [firstError, lastError]).enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(50 + index), "state\(index)", [], [
                .loadGlobal(result: value, symbol: global), .returnValue(value),
            ])
        }
        let renderValue = arena.appendExpr(.symbolRef(parameter.symbol))
        var renderBody: [KIRInstruction] = [.constValue(result: renderValue, value: .symbolRef(parameter.symbol))]
        let rendered = call("kk_any_to_string", [renderValue, int(1)], &renderBody)
        renderBody.append(.returnValue(rendered))
        function(60, "render", [parameter], renderBody)
        let errorArg = arena.appendExpr(.symbolRef(parameter.symbol))
        var messageBody: [KIRInstruction] = [.constValue(result: errorArg, value: .symbolRef(parameter.symbol))]
        let message = call("__kk_throwable_message", [errorArg], &messageBody)
        messageBody.append(.returnValue(message))
        function(61, "throwableMessage", [parameter], messageBody)
        function(62, "argumentErrorType", [], [
            .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.IllegalArgumentException"))),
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
        const normal = {
            5: "[2, 3]", 6: "[3, 2, 1]", 8: "[11, 12, 13]", 10: "[(1, 2), (2, 3)]",
            11: "[IndexedValue(index=0, value=1), IndexedValue(index=1, value=2), IndexedValue(index=2, value=3)]",
            12: "([1, 2, 3], [11, 12, 13])", 13: "[[1, 2], [3]]",
            14: "[(1, 11), (2, 12), (3, 13)]", 16: "[3, 2, 1]", 19: "[3, 2, 1]",
        };
        const outer = {
            0: [1,4,3,0,0,0], 1: [1,0,0,0,0,0], 2: [1,1,0,0,0,0],
            3: [1,1,1,0,0,0], 5: [1,2,1,0,0,0], 6: [1,2,2,0,0,0],
        };
        const chunked = {
            ...outer, 0: [1,5,3,0,0,0], 3: [1,2,1,0,0,0],
            5: [1,2,0,0,0,0], 6: [1,3,2,0,0,0], 12: [1,1,0,0,0,0],
        };
        const flatten = {
            ...outer, 0: [1,4,3,3,6,3], 5: [1,2,1,1,4,3], 6: [1,2,2,1,4,3],
            7: [1,1,1,1,0,0], 8: [1,1,1,1,1,0], 9: [1,1,1,1,1,1],
            10: [1,1,1,1,2,1], 11: [1,1,1,1,2,2],
        };
        const zip = {
            ...outer, 0: [1,4,3,1,3,3], 2: [1,1,0,1,0,0], 3: [1,1,1,1,1,0],
            5: [1,2,1,1,1,1], 6: [1,2,2,1,2,1], 7: [1,0,0,1,0,0],
            8: [1,1,0,1,1,0], 9: [1,1,1,1,1,1], 10: [1,2,1,1,2,1], 11: [1,2,2,1,2,2],
        };
        let tested = 0;
        for (let mode = 0; mode < 20; ++mode) {
            const stages = [0,1,2,3,5,6];
            if (mode === 8 || mode === 14) stages.push(7,8,9,10,11);
            if (mode === 13) stages.push(12);
            for (const stage of stages) {
                const instance = await WebAssembly.instantiate(module), e = instance.exports;
                const result = mode === 13 ? e.probe13(BigInt(stage), 2n) : mode === 4 ? e.probe4(BigInt(stage), 10n) : mode === 5 ? e.probe5(BigInt(stage), 1n) : e["probe" + mode](BigInt(stage));
                const counts = [0,1,2,3,4,5].map(i => Number(e["state" + i]()));
                const expected = (mode === 8 ? flatten : mode === 14 ? zip : mode === 13 ? chunked : outer)[stage];
                assert.deepEqual(counts, expected);
                if (stage === 0 || stage === 12) {
                    assert.equal(e.state6(), 0n);
                    assert.equal(e.state7(), 0n);
                    const p = Number(e.render(result)), view = new DataView(e.memory.buffer);
                    const data = Number(view.getBigInt64(p, true));
                    const length = Number(view.getBigInt64(p + 16, true));
                    assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                        stage === 12 ? "[]" : (normal[mode] ?? "[1, 2, 3]"));
                } else {
                    assert.equal(result, 0n);
                    assert.notEqual(e.state6(), 0n);
                    assert.equal(e.state7(), e.state6());
                }
                ++tested;
            }
        }
        // Invalid size must win even over an iterator factory that would throw.
        for (const size of [0n, -1n]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e.probe13(1n, size), 0n);
            assert.equal(e.state0(), 0n);
            assert.equal(e.state1(), 0n);
            assert.equal(e.state2(), 0n);
            assert.equal(e.state6(), 0n);
            assert.notEqual(e.state7(), 0n);
            ++tested;
        }
        for (const [size, expected] of [[1n, "[[1], [2], [3]]"], [4n, "[[1, 2, 3]]"]]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e.probe13(0n, size);
            assert.equal(e.state7(), 0n);
            assert.deepEqual([e.state0(), e.state1(), e.state2()], [1n, 5n, 3n]);
            const p = Number(e.render(result)), view = new DataView(e.memory.buffer);
            const data = Number(view.getBigInt64(p, true)), length = Number(view.getBigInt64(p + 16, true));
            assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)), expected);
            ++tested;
        }
        // Kotlin take(0) does not call even a throwing iterator factory;
        // take(n) stops after the nth next without one more hasNext.
        for (const [size, stage, text, counts] of [
            [0n, 1n, "[]", [0n,0n,0n]], [0n, 2n, "[]", [0n,0n,0n]],
            [1n, 5n, "[1]", [1n,1n,1n]], [1n, 6n, "[1]", [1n,1n,1n]],
            [2n, 0n, "[1, 2]", [1n,2n,2n]], [3n, 0n, "[1, 2, 3]", [1n,3n,3n]],
            [4n, 0n, "[1, 2, 3]", [1n,4n,3n]],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e.probe4(stage, size);
            assert.equal(e.state6(), 0n);
            assert.equal(e.state7(), 0n);
            assert.deepEqual([e.state0(), e.state1(), e.state2()], counts);
            const p = Number(e.render(result)), view = new DataView(e.memory.buffer);
            const data = Number(view.getBigInt64(p, true)), length = Number(view.getBigInt64(p + 16, true));
            assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)), text);
            ++tested;
        }
        for (const mode of [4, 5]) for (const size of [-1n, -17n, -2147483648n]) {
            // A negative count is rejected before the factory, even if the
            // factory would throw a different user error.
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e["probe" + mode](1n, size), 0n);
            assert.deepEqual([e.state0(), e.state1(), e.state2()], [0n,0n,0n]);
            assert.equal(e.state6(), 0n);
            assert.notEqual(e.state7(), 0n);
            const view = new DataView(e.memory.buffer), error = Number(e.state7());
            assert.equal(view.getBigInt64(error - 16, true), e.argumentErrorType());
            const p = Number(e.throwableMessage(e.state7()));
            const data = Number(view.getBigInt64(p, true)), length = Number(view.getBigInt64(p + 16, true));
            assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                "Requested element count " + size + " is less than zero.");
            ++tested;
        }
        console.log(tested + " collection iterator cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "148 collection iterator cases\n")
    }

}
