@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {

    @Test
    func joinToStringHonorsLimitAndStopsAtFirstException() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        let stage = SymbolID(rawValue: 30)
        let iterator = SymbolID(rawValue: 31)
        let firstError = SymbolID(rawValue: 32)
        let lastError = SymbolID(rawValue: 33)
        let renderObject = SymbolID(rawValue: 34)
        let size = SymbolID(rawValue: 35)
        // Iterator factory, hasNext, next, transform, rendering.
        let counts = (0..<5).map { SymbolID(rawValue: Int32(40 + $0)) }
        var declarations = ([stage, iterator, firstError, lastError, renderObject, size] + counts).map {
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
            let previousError = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: previousError, symbol: firstError))
            body.append(.jumpIfEqual(lhs: previousError, rhs: int(0), target: 11))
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
        // Map.Entry's erased operations read live values rather than the
        // cached pair slot, and must stop if that lookup throws.
        var entryFailureBody: [KIRInstruction] = []
        let entryFailureReceiver = arena.appendExpr(.symbolRef(parameter.symbol))
        let entryPrior = arena.appendExpr(.unit)
        entryFailureBody.append(.loadGlobal(result: entryPrior, symbol: counts[3]))
        let entryAttempt = call("kk_op_add", [entryPrior, int(1)], &entryFailureBody)
        entryFailureBody.append(.storeGlobal(value: entryAttempt, symbol: counts[3]))
        entryFailureBody.append(.storeGlobal(value: entryFailureReceiver, symbol: firstError))
        entryFailureBody.append(.rethrow(value: entryFailureReceiver))
        function(19, "entrySemanticsThrowingEquals", [
            parameter, KIRParameter(symbol: SymbolID(rawValue: 106), type: type),
        ], entryFailureBody)
        for (id, name, hashes, fails) in [
            (Int32(20), "entrySemanticsEqual", false, false),
            (Int32(21), "entrySemanticsHash", true, false),
            (Int32(22), "entrySemanticsEqualsThrows", false, true),
            (Int32(23), "entrySemanticsHashThrows", true, true),
        ] {
            var entryBody: [KIRInstruction] = []
            func map(_ value: Int64, blocker: KIRExprID? = nil) -> KIRExprID {
                let count = int(blocker == nil ? 1 : 2)
                let keys = call("kk_array_new", [count], &entryBody)
                let values = call("kk_array_new", [count], &entryBody)
                if let blocker {
                    _ = call("kk_array_set", [keys, int(0), blocker], &entryBody)
                    _ = call("kk_array_set", [values, int(0), int(99)], &entryBody)
                }
                let index = int(blocker == nil ? 0 : 1)
                _ = call("kk_array_set", [keys, index, int(7)], &entryBody)
                _ = call("kk_array_set", [values, index, int(value)], &entryBody)
                return call("__kk_hash_map_of", [keys, values, count], &entryBody)
            }
            let blocker = fails ? call("__kk_illegal_state_exception_new", [], &entryBody) : nil
            let leftMap = map(11, blocker: blocker)
            let rightMap = map(12)
            let left = call("__kk_wasm_map_entry", [leftMap, int(7)], &entryBody)
            let right = call("__kk_wasm_map_entry", [rightMap, int(7)], &entryBody)
            if let blocker {
                _ = call("kk_object_register_equals_override",
                         [blocker, arena.appendExpr(.symbolRef(SymbolID(rawValue: 19)))], &entryBody)
            } else {
                _ = call("__kk_mutable_map_put", [leftMap, int(7), int(12)], &entryBody)
            }
            let error = arena.appendExpr(.unit)
            let result = hashes
                ? call("kk_any_member_hashCode", [left], &entryBody, thrown: error)
                : call("kk_any_member_equals", [left, right], &entryBody, thrown: error)
            entryBody.append(.storeGlobal(value: error, symbol: lastError))
            entryBody.append(.returnValue(result))
            function(id, name, [], entryBody)
        }

        callback(1, "hasNext") { body in
            let value = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: value, symbol: counts[2]))
            let count = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: count, symbol: size))
            let has = call("kk_op_lt", [value, count], &body)
            body.append(.returnValue(has))
        }
        let collisionParams = [KIRParameter(symbol: SymbolID(rawValue: 106), type: type),
                               KIRParameter(symbol: SymbolID(rawValue: 107), type: type)]
        let collisionCases: [(Int32, String, String, Bool)] = [
            (28, "renderIndexed", "__kk_wasm_indexed_value_new", false),
            (29, "renderPair", "__kk_pair_new", false),
            (30, "renderIndexedDirect", "__kk_wasm_indexed_value_new", true),
        ]
        for (id, name, constructor, direct) in collisionCases {
            let args = collisionParams.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var tupleBody: [KIRInstruction] = zip(args, collisionParams).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let tuple = call(constructor, args, &tupleBody)
            let rendered = direct
                ? call("__kk_wasm_indexed_value_to_string", [tuple], &tupleBody)
                : call("kk_any_to_string", [tuple, int(1)], &tupleBody)
            tupleBody.append(.returnValue(rendered))
            function(id, name, collisionParams, tupleBody)
        }
        callback(2, "next") { body in
            let currentStage = arena.appendExpr(.unit)
            let value = arena.appendExpr(.unit)
            let nextCount = arena.appendExpr(.unit)
            body.append(.loadGlobal(result: currentStage, symbol: stage))
            // Stage 6 throws specifically while pulling the discarded
            // third element for a limit of two.
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(6), target: 22))
            body.append(.jump(23))
            body.append(.label(22))
            body.append(.loadGlobal(result: nextCount, symbol: counts[2]))
            body.append(.jumpIfEqual(lhs: nextCount, rhs: int(3), target: 10))
            body.append(.label(23))
            body.append(.jumpIfEqual(lhs: currentStage, rhs: int(5), target: 20))
            body.append(.returnValue(int(7)))
            body.append(.label(20))
            body.append(.loadGlobal(result: value, symbol: renderObject))
            body.append(.returnValue(value))
        }
        callback(3, "transform") { body in body.append(.returnValue(str("ok"))) }
        callback(4, "render") { body in body.append(.returnValue(str("rendered"))) }

        // Map.Entry.toString has a live map value getter between the two render calls.
        var entryEqualsBody: [KIRInstruction] = []
        let entryEqualsCount = arena.appendExpr(.unit)
        entryEqualsBody.append(.loadGlobal(result: entryEqualsCount, symbol: counts[3]))
        let incremented = call("kk_op_add", [entryEqualsCount, int(1)], &entryEqualsBody)
        entryEqualsBody.append(.storeGlobal(value: incremented, symbol: counts[3]))
        let keyError = call("__kk_illegal_state_exception_new", [], &entryEqualsBody)
        entryEqualsBody.append(.storeGlobal(value: keyError, symbol: firstError))
        entryEqualsBody.append(.rethrow(value: keyError))
        function(12, "entryEquals", [parameter, KIRParameter(symbol: SymbolID(rawValue: 105), type: type)],
                 entryEqualsBody)
        for (id, name, firstThrows, getterThrows) in [
            (Int32(13), "entryKeyRenderFails", true, false),
            (Int32(14), "entryGetterFails", false, true),
            (Int32(15), "entryValueRenderFails", false, false),
        ] {
            var entryBody: [KIRInstruction] = [.storeGlobal(value: int(getterThrows ? 0 : 5), symbol: stage)]
            for global in counts + [firstError, lastError] {
                entryBody.append(.storeGlobal(value: int(0), symbol: global))
            }
            let element = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Element"))],
                               &entryBody)
            let key = firstThrows ? element : int(7)
            let blocker = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Key"))],
                               &entryBody)
            let count = int(getterThrows ? 2 : 1)
            let keys = call("kk_array_new", [count], &entryBody)
            let values = call("kk_array_new", [count], &entryBody)
            if getterThrows {
                _ = call("kk_array_set", [keys, int(0), blocker], &entryBody)
                _ = call("kk_array_set", [values, int(0), int(11)], &entryBody)
            }
            let index = int(getterThrows ? 1 : 0)
            _ = call("kk_array_set", [keys, index, key], &entryBody)
            _ = call("kk_array_set", [values, index, element], &entryBody)
            let map = call("__kk_hash_map_of", [keys, values, count], &entryBody)
            let entry = call("__kk_wasm_map_entry", [map, key], &entryBody)
            _ = call("kk_object_register_any_to_string",
                     [element, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &entryBody)
            if getterThrows {
                _ = call("kk_object_register_equals_override",
                         [blocker, arena.appendExpr(.symbolRef(SymbolID(rawValue: 12)))], &entryBody)
            }
            let error = arena.appendExpr(.unit)
            let rendered = call("__kk_wasm_entry_to_string", [entry], &entryBody, thrown: error)
            entryBody.append(.storeGlobal(value: error, symbol: lastError))
            entryBody.append(.returnValue(rendered))
            function(id, name, [], entryBody)
        }

        let stageParam = SymbolID(rawValue: 101)
        let stageExpr = arena.appendExpr(.symbolRef(stageParam))
        let limitParam = SymbolID(rawValue: 102)
        let limit = arena.appendExpr(.symbolRef(limitParam))
        let sizeParam = SymbolID(rawValue: 103)
        let sizeExpr = arena.appendExpr(.symbolRef(sizeParam))
        let maskParam = SymbolID(rawValue: 104)
        let mask = arena.appendExpr(.symbolRef(maskParam))
        var body: [KIRInstruction] = [
            .constValue(result: stageExpr, value: .symbolRef(stageParam)),
            .storeGlobal(value: stageExpr, symbol: stage),
            .constValue(result: limit, value: .symbolRef(limitParam)),
            .constValue(result: sizeExpr, value: .symbolRef(sizeParam)),
            .storeGlobal(value: sizeExpr, symbol: size),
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
        // Exercise the erased Triple renderer with a registered element override.
        for position in 0...3 {
            var tupleBody: [KIRInstruction] = []
            for global in counts + [firstError, lastError] {
                tupleBody.append(.storeGlobal(value: int(0), symbol: global))
            }
            tupleBody.append(.storeGlobal(value: int(position == 3 ? 0 : 5), symbol: stage))
            let element = call("kk_object_new",
                               [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.TripleElement"))],
                               &tupleBody)
            _ = call("kk_object_register_any_to_string",
                     [element, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &tupleBody)
            let fields = (0..<3).map { index in
                index >= position || position == 3 ? element : int(Int64(index + 1))
            }
            let tuple = call("__kk_triple_new", fields, &tupleBody)
            let error = arena.appendExpr(.unit)
            let rendered = call("__kk_any_to_string_throwing", [tuple, int(1)],
                                &tupleBody, thrown: error)
            tupleBody.append(.storeGlobal(value: error, symbol: lastError))
            tupleBody.append(.returnValue(rendered))
            function(Int32(24 + position), "tripleRender\(position)", [], tupleBody)
        }
        let params = [stageParam, limitParam, sizeParam].map { KIRParameter(symbol: $0, type: type) }
        let arguments = [source, str(","), str("["), str("]"), limit, str("..."), transform]
        var maskedBody = body
        let thrown = arena.appendExpr(.unit)
        let result = call("__kk_wasm_join_to_string_full", arguments, &body, thrown: thrown)
        body.append(.storeGlobal(value: thrown, symbol: lastError))
        body.append(.returnValue(result))
        function(6, "join", params, body)

        // Raw Map renderer has its own iterator and inline Entry rendering path.
        for (id, name, keyRenders, fails) in [
            (Int32(16), "mapRenderKeyFails", true, true),
            (Int32(17), "mapRenderValueFails", false, true),
            (Int32(18), "mapRenderSuccess", true, false),
        ] {
            var mapBody: [KIRInstruction] = [.storeGlobal(value: int(fails ? 5 : 0), symbol: stage)]
            for global in counts + [firstError, lastError] {
                mapBody.append(.storeGlobal(value: int(0), symbol: global))
            }
            let element = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Element"))],
                               &mapBody)
            let keys = call("kk_array_new", [int(1)], &mapBody)
            let values = call("kk_array_new", [int(1)], &mapBody)
            _ = call("kk_array_set", [keys, int(0), keyRenders ? element : int(7)], &mapBody)
            _ = call("kk_array_set", [values, int(0), element], &mapBody)
            let map = call("__kk_hash_map_of", [keys, values, int(1)], &mapBody)
            _ = call("kk_object_register_any_to_string",
                     [element, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &mapBody)
            let error = arena.appendExpr(.unit)
            let rendered = call("__kk_wasm_map_to_string", [map], &mapBody, thrown: error)
            mapBody.append(.storeGlobal(value: error, symbol: lastError))
            mapBody.append(.returnValue(rendered))
            function(id, name, [], mapBody)
        }

        let maskedThrown = arena.appendExpr(.unit)
        maskedBody.append(.constValue(result: mask, value: .symbolRef(maskParam)))
        let maskedResult = call("__kk_wasm_join_to_string_full", arguments + [mask],
                                &maskedBody, thrown: maskedThrown)
        maskedBody.append(.storeGlobal(value: maskedThrown, symbol: lastError))
        maskedBody.append(.returnValue(maskedResult))
        function(7, "joinMasked", params + [KIRParameter(symbol: maskParam, type: type)], maskedBody)
        // Exercise the raw Pair/IndexedValue renderer in this same emitted module.
        let pairCases: [(Int32, String, String, String, Bool)] = [
            (8, "pairFirstFails", "__kk_pair_new", "__kk_wasm_pair_to_string", true),
            (9, "pairSecondFails", "__kk_pair_new", "__kk_wasm_pair_to_string", false),
            (10, "indexedValueFails", "__kk_wasm_indexed_value_new", "__kk_wasm_indexed_value_to_string", false),
        ]
        for (id, name, constructor, renderer, firstThrows) in pairCases {
            var pairBody: [KIRInstruction] = [.storeGlobal(value: int(5), symbol: stage)]
            for global in counts + [firstError, lastError] {
                pairBody.append(.storeGlobal(value: int(0), symbol: global))
            }
            let element = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Element"))],
                               &pairBody)
            _ = call("kk_object_register_any_to_string",
                     [element, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &pairBody)
            let pair = call(constructor, [firstThrows ? element : int(7), element], &pairBody)
            let error = arena.appendExpr(.unit)
            let rendered = call(renderer, [pair], &pairBody, thrown: error)
            pairBody.append(.storeGlobal(value: error, symbol: lastError))
            pairBody.append(.returnValue(rendered))
            function(id, name, [], pairBody)
        }
        for (index, global) in (counts + [firstError, lastError]).enumerated() {
            let value = arena.appendExpr(.unit)
            function(Int32(50 + index), "state\(index)", [], [
                .loadGlobal(result: value, symbol: global), .returnValue(value),
            ])
        }
        var collectionBody: [KIRInstruction] = [
            .constValue(result: stageExpr, value: .symbolRef(stageParam)),
            .storeGlobal(value: stageExpr, symbol: stage),
            .constValue(result: sizeExpr, value: .symbolRef(sizeParam)),
            .storeGlobal(value: sizeExpr, symbol: size),
        ]
        for global in counts + [firstError, lastError] {
            collectionBody.append(.storeGlobal(value: int(0), symbol: global))
        }
        let collection = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Iterable"))],
                              &collectionBody)
        let collectionIterator = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Iterator"))],
                                      &collectionBody)
        collectionBody.append(.storeGlobal(value: collectionIterator, symbol: iterator))
        let collectionElement = call("kk_object_new", [int(2), int(WasmRuntimeHelpers.stableNominalTypeID("test.Element"))],
                                     &collectionBody)
        _ = call("kk_object_register_any_to_string",
                 [collectionElement, arena.appendExpr(.symbolRef(SymbolID(rawValue: 5)))], &collectionBody)
        collectionBody.append(.storeGlobal(value: collectionElement, symbol: renderObject))
        for (object, name, methods) in [
            (collection, "kotlin.collections.Iterable", [(Int64(0), Int32(1))]),
            (collectionIterator, "kotlin.collections.Iterator", [(Int64(0), Int32(2)), (Int64(1), Int32(3))]),
        ] {
            _ = call("kk_object_register_itable_iface",
                     [object, int(WasmRuntimeHelpers.stableNominalTypeID(name)), int(0)], &collectionBody)
            for (slot, id) in methods {
                _ = call("kk_object_register_itable_method",
                         [object, int(0), int(slot), arena.appendExpr(.symbolRef(SymbolID(rawValue: id)))], &collectionBody)
            }
        }
        let collectionThrown = arena.appendExpr(.unit)
        let collectionResult = call("__kk_wasm_list_to_string", [collection], &collectionBody, thrown: collectionThrown)
        collectionBody.append(.storeGlobal(value: collectionThrown, symbol: lastError))
        collectionBody.append(.returnValue(collectionResult))
        function(11, "collectionRender", [
            KIRParameter(symbol: stageParam, type: type), KIRParameter(symbol: sizeParam, type: type),
        ], collectionBody)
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
        for (const [name, renders, comparisons] of [
            ["entryKeyRenderFails", 1n, 0n],
            ["entryGetterFails", 0n, 1n],
            ["entryValueRenderFails", 1n, 0n],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e[name](), 0n);
            assert.equal(e.state4(), renders);
            assert.equal(e.state3(), comparisons);
            assert.notEqual(e.state5(), 0n);
            assert.equal(e.state6(), e.state5());
        }
        const cases = [];
        {
            const e=(await WebAssembly.instantiate(module)).exports;
            function readText(p) {
                const view=new DataView(e.memory.buffer);
                const data=Number(view.getBigInt64(Number(p),true));
                const length=Number(view.getBigInt64(Number(p)+16,true));
                return new TextDecoder().decode(new Uint8Array(e.memory.buffer,data,length));
            }
            const collision=e.renderPair(7n,8n);
            assert.equal(readText(collision),"(7, 8)");
            assert(collision>8n && collision<=2147483647n && (collision&7n)===0n);
            for(const index of [collision,-2147483648n,-1n,0n,2147483647n]) {
                const expected=`IndexedValue(index=${index}, value=(7, 8))`;
                assert.equal(readText(e.renderIndexed(index,collision)),expected);
                assert.equal(readText(e.renderIndexedDirect(index,collision)),expected);
            }
            assert.equal(readText(e.renderPair(collision,collision)),"((7, 8), (7, 8))");
        }
        for (const size of [0, 3])
            for (const limit of [-2, -1, 0, 1, 2, 3, 4]) cases.push([0, limit, size, 0]);
        for (const [name, expected] of [
            ["entrySemanticsEqual", 1n], ["entrySemanticsHash", 11n],
            ["entrySemanticsEqualsThrows", 0n], ["entrySemanticsHashThrows", 0n],
        ]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e[name](), expected);
            if (name.endsWith("Throws")) {
                assert.equal(e.state3(), 1n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            } else {
                assert.equal(e.state6(), 0n);
            }
        }
        cases.push([6, 2, 3, 0], [0, 0, 3, 8]);
        for (const stage of [1, 2, 3, 4, 5]) cases.push([stage, -1, 3, 0]);
        for (const stage of [0, 1, 2, 3, 5]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e.collectionRender(BigInt(stage), 3n);
            const counts = [0, 1, 2, 3, 4].map(i => Number(e["state" + i]()));
            if (stage === 0) {
                assert.deepEqual(counts, [1, 4, 3, 0, 0]);
                const p = Number(result), view = new DataView(e.memory.buffer);
                const data = Number(view.getBigInt64(p, true));
                const length = Number(view.getBigInt64(p + 16, true));
                assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)), "[7, 7, 7]");
                assert.equal(e.state6(), 0n);
            } else {
                const expected = {1: [1, 0, 0, 0, 0], 2: [1, 1, 0, 0, 0],
                                  3: [1, 1, 1, 0, 0], 5: [1, 1, 1, 0, 1]};
                assert.deepEqual(counts, expected[stage]);
                assert.equal(result, 0n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            }
        }
        const failureCounts = {
            1: [1, 0, 0, 0, 0], 2: [1, 1, 0, 0, 0], 3: [1, 1, 1, 0, 0],
            4: [1, 1, 1, 1, 0], 5: [1, 1, 1, 0, 1], 6: [1, 3, 3, 2, 0],
        };
        for (const name of ["mapRenderKeyFails", "mapRenderValueFails", "mapRenderSuccess"]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e[name]();
            if (name === "mapRenderSuccess") {
                const view = new DataView(e.memory.buffer), p = Number(result);
                const data = Number(view.getBigInt64(p, true));
                const length = Number(view.getBigInt64(p + 16, true));
                assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                             "{rendered=rendered}");
                assert.equal(e.state4(), 2n);
                assert.equal(e.state5(), 0n);
                assert.equal(e.state6(), 0n);
            } else {
                assert.equal(result, 0n);
                assert.equal(e.state4(), 1n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            }
        }
        let tested = 0;
        for (let position = 0; position < 4; ++position) {
            const e = (await WebAssembly.instantiate(module)).exports;
            const result = e["tripleRender" + position]();
            if (position < 3) {
                assert.equal(e.state4(), 1n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            } else {
                assert.equal(e.state4(), 3n);
                assert.equal(e.state5(), 0n);
                assert.equal(e.state6(), 0n);
                const p = Number(result), view = new DataView(e.memory.buffer);
                const data = Number(view.getBigInt64(p, true));
                const length = Number(view.getBigInt64(p + 16, true));
                assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)),
                             "(rendered, rendered, rendered)");
            }
        }
        for (const masked of [false, true]) for (const [stage, limit, size, mask] of cases) {
            if (!masked && mask !== 0) continue;
            const instance = await WebAssembly.instantiate(module);
            const e = instance.exports;
            const result = masked
                ? e.joinMasked(BigInt(stage), BigInt(limit), BigInt(size), BigInt(mask))
                : e.join(BigInt(stage), BigInt(limit), BigInt(size));
            const counts = [0, 1, 2, 3, 4].map(i => Number(e["state" + i]()));
            if (stage === 0) {
                const effective = mask === 8 ? -1 : limit;
                const take = effective < 0 ? size : Math.min(size, effective);
                const truncated = effective >= 0 && size > effective;
                const visited = take + Number(truncated);
                assert.deepEqual(counts, [1, visited + Number(!truncated), visited, take, 0]);
                const p = Number(result), view = new DataView(e.memory.buffer);
                const data = Number(view.getBigInt64(p, true));
                const length = Number(view.getBigInt64(p + 16, true));
                const expected = "[" + Array(take).fill("ok").concat(truncated ? ["..."] : []).join(",") + "]";
                assert.equal(new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length)), expected);
                assert.equal(e.state5(), 0n);
                assert.equal(e.state6(), 0n);
            } else {
                assert.deepEqual(counts, failureCounts[stage]);
                assert.equal(result, 0n);
                assert.notEqual(e.state5(), 0n);
                assert.equal(e.state6(), e.state5());
            }
            ++tested;
        }
        for (const name of ["pairFirstFails", "pairSecondFails", "indexedValueFails"]) {
            const e = (await WebAssembly.instantiate(module)).exports;
            assert.equal(e[name](), 0n);
            assert.equal(e.state4(), 1n);
            assert.notEqual(e.state5(), 0n);
            assert.equal(e.state6(), e.state5());
        }
        console.log(tested + " joinToString cases and 3 pair-like rendering cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "41 joinToString cases and 3 pair-like rendering cases\n")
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
        _ = call("__kk_type_register_iface", [integer(100), integer(marker)])
        printInt(call("kk_op_is", [plainObject, token("example.Marker")]))

        let cast = call("kk_op_cast", [text, comparable], canThrow: true)
        body.append(println(interner.intern("__kk_println_raw"), cast))

        // Nominal Pair storage must have structural erased equality and
        // hashing, without changing reference identity or other nominal tags.
        let pair = call("__kk_pair_new", [integer(7), integer(11)])
        let equal = call("__kk_pair_new", [integer(7), integer(11)])
        let different = call("__kk_pair_new", [integer(7), integer(12)])
        let nested = call("__kk_pair_new", [pair, integer(13)])
        let nestedEqual = call("__kk_pair_new", [equal, integer(13)])
        printInt(call("kk_any_member_equals", [pair, equal]))
        printInt(call("kk_any_member_equals", [pair, different]))
        printInt(call("kk_any_member_equals", [pair, plainObject]))
        printInt(call("__kk_wasm_identity_eq", [pair, equal]))
        printInt(call("kk_any_member_hashCode", [pair]))
        printInt(call("kk_any_member_equals", [nested, nestedEqual]))
        printInt(call("kk_any_member_hashCode", [nested]))

        let triple = call("__kk_triple_new", [integer(1), integer(2), integer(3)])
        let equalTriple = call("__kk_triple_new", [integer(1), integer(2), integer(3)])
        let differentTriple = call("__kk_triple_new", [integer(1), integer(2), integer(4)])
        let tripleOfPair = call("__kk_triple_new", [pair, integer(13), integer(17)])
        let equalTripleOfPair = call("__kk_triple_new", [equal, integer(13), integer(17)])
        printInt(call("kk_any_member_equals", [triple, equalTriple]))
        printInt(call("kk_any_member_equals", [triple, differentTriple]))
        printInt(call("kk_any_member_equals", [triple, pair]))
        printInt(call("kk_any_member_equals", [pair, triple]))
        printInt(call("__kk_wasm_identity_eq", [triple, equalTriple]))
        printInt(call("kk_any_member_hashCode", [triple]))
        printInt(call("kk_any_member_equals", [tripleOfPair, equalTripleOfPair]))
        printInt(call("kk_any_member_hashCode", [tripleOfPair]))
        body.append(.returnUnit)

        let main = makeFunction(symbol: entry, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [arena.appendDecl(.function(main))])],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: entry)))
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "1\n1\n1\n0\n0\n0\n1\na\n1\n0\n0\n0\n228\n1\n7081\n1\n0\n0\n0\n0\n1026\n1\n219528\n")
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
