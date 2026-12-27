@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func arrayIsEmptyHelperProducesI64Result() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let size = arena.appendExpr(.unit)
        let array = arena.appendExpr(.unit)
        let empty = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: size, value: .intLiteral(0)),
            .call(callee: interner.intern("kk_array_new"), arguments: [size], result: array, canThrow: false),
            .call(callee: interner.intern("kk_array_is_empty"), arguments: [array], result: empty, canThrow: false),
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
        let bytes = try emit(module, entry: mainSymbol)
        let run = try runUnderNode(bytes)
        #expect(run?.status == 0)
    }

}

extension WasmCodegenTests {
    @Test
    func boxUnboxInlineEmissionPreservesKnownAndUnknownHelperShapes() {
        var knownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_double", code: &knownBox.code,
            ctx: knownBox.emission.ctx, emission: knownBox.emission
        )
        #expect(knownBox.code.bytes == [WasmOpcode.call, 0])

        var unknownBox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_box_unknown", code: &unknownBox.code,
            ctx: unknownBox.emission.ctx, emission: unknownBox.emission
        )
        #expect(unknownBox.code.bytes.isEmpty)

        var knownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_float", code: &knownUnbox.code,
            ctx: knownUnbox.emission.ctx, emission: knownUnbox.emission
        )
        #expect(knownUnbox.code.bytes == [WasmOpcode.call, 0])

        var unknownUnbox = makeBoxUnboxEmission()
        WasmRuntimeHelpers.emitInlineCallee(
            name: "kk_unbox_unknown", code: &unknownUnbox.code,
            ctx: unknownUnbox.emission.ctx, emission: unknownUnbox.emission
        )
        #expect(unknownUnbox.code.bytes.isEmpty)

        // Heap membership is an unsigned range check followed by alignment.
        // Pin the stack-producing ABI sequence for both argument and scratch locals.
        for valueLocal in [0, 3] {
            var actual = WasmCode()
            let ctx = knownBox.emission.ctx
            WasmRuntimeHelpers.emitIsHeapObject(&actual, ctx: ctx, valueLocal: valueLocal)
            var expected = WasmCode()
            expected.localGet(valueLocal)
            expected.globalGet(ctx.dataEndGlobal)
            expected.op(WasmOpcode.i64GeU)
            expected.localGet(valueLocal)
            expected.globalGet(ctx.heapGlobal)
            expected.op(WasmOpcode.i64LtU)
            expected.op(WasmOpcode.i32And)
            expected.localGet(valueLocal)
            expected.i64Const(7)
            expected.op(WasmOpcode.i64And)
            expected.op(WasmOpcode.i64Eqz)
            expected.op(WasmOpcode.i32And)
            #expect(actual.bytes == expected.bytes)
        }
    }

    private func makeBoxUnboxEmission() -> (emission: WasmFunctionEmission, code: WasmCode) {
        let interner = StringInterner()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("boxUnboxProbe"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: [],
            isSuspend: false,
            isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])],
            arena: arena
        )
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.thrownGlobal = context.module.addGlobal(initialValue: 0, name: "thrown")
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        return (WasmFunctionEmission(ctx: context, function: function), WasmCode())
    }
}

extension WasmCodegenTests {
    @Test
    func runsNullablePrimitiveEqualityHelpersUnderNodeWASI() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func e(_ kind: KIRExprKind = .unit) -> KIRExprID { arena.appendExpr(kind) }
        var body: [KIRInstruction] = []
        func int(_ value: Int64) -> KIRExprID { e(.intLiteral(value)) }
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = e()
            body.append(.call(symbol: nil, callee: interner.intern(name),
                              arguments: arguments, result: result,
                              canThrow: false, thrownResult: nil))
            return result
        }
        func printInt(_ value: KIRExprID) {
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }
        func compare(_ name: String, _ lhs: KIRExprID, _ rhs: KIRExprID, _ flag: Int64) {
            printInt(call(name, [lhs, rhs, int(flag)]))
        }

        let null = int(Int64.min)
        let five = int(5)
        compare("kk_nullable_primitive_eq", null, null, 1)
        compare("kk_nullable_primitive_ne", null, null, 1)
        compare("kk_nullable_primitive_eq", null, five, 1)
        compare("kk_nullable_primitive_ne", null, five, 1)
        compare("kk_nullable_primitive_eq", five, five, 0)
        compare("kk_nullable_primitive_eq", five, null, 0)

        let negativeZeroDouble = call("kk_box_double_nonnull", [e(.doubleLiteral(-0.0))])
        let positiveZeroDoubleBits = int(0)
        let doubleNaNBits = int(Int64(bitPattern: Double.nan.bitPattern))
        let boxedDoubleNaN = call("kk_box_double_nonnull", [doubleNaNBits])
        compare("kk_nullable_primitive_eq", negativeZeroDouble, positiveZeroDoubleBits, 2)
        compare("kk_nullable_primitive_ne", negativeZeroDouble, positiveZeroDoubleBits, 2)
        compare("kk_nullable_primitive_eq", boxedDoubleNaN, doubleNaNBits, 2)
        compare("kk_nullable_primitive_ne", boxedDoubleNaN, doubleNaNBits, 2)
        compare("kk_nullable_primitive_eq", null, positiveZeroDoubleBits, 2)
        let positiveZeroDouble = call("kk_box_double_nonnull", [positiveZeroDoubleBits])
        compare("kk_nullable_primitive_eq", negativeZeroDouble, positiveZeroDouble, 4)
        compare("kk_nullable_primitive_eq", boxedDoubleNaN, boxedDoubleNaN, 4)
        compare("kk_nullable_primitive_eq", null, null, 4)

        let negativeZeroFloat = call("kk_box_float", [int(Int64(Int32.min))])
        let positiveZeroFloatBits = int(0)
        let floatNaNBits = int(Int64(Float.nan.bitPattern))
        let boxedFloatNaN = call("kk_box_float", [floatNaNBits])
        compare("kk_nullable_primitive_eq", negativeZeroFloat, positiveZeroFloatBits, 3)
        compare("kk_nullable_primitive_eq", boxedFloatNaN, floatNaNBits, 3)
        let positiveZeroFloat = call("kk_box_float", [positiveZeroFloatBits])
        compare("kk_nullable_primitive_eq", negativeZeroFloat, positiveZeroFloat, 5)
        compare("kk_nullable_primitive_eq", boxedFloatNaN, boxedFloatNaN, 5)
        compare("kk_nullable_primitive_eq", null, null, 5)
        compare("kk_nullable_primitive_eq", null, positiveZeroFloat, 5)

        let boxedLongMinimum = call("kk_box_long_nonnull", [int(Int64.min)])
        compare("kk_nullable_primitive_eq", boxedLongMinimum, null, 1)
        compare("kk_nullable_primitive_ne", boxedLongMinimum, null, 1)
        compare("kk_nullable_primitive_eq", boxedLongMinimum, int(Int64.min), 0)
        let unboxedLongMinimum = call("kk_unbox_long", [boxedLongMinimum])
        compare("kk_nullable_primitive_eq", call("kk_op_add", [unboxedLongMinimum, int(1)]), int(Int64.min + 1), 0)
        let boxedULongHighBit = call("kk_box_ulong_nonnull", [int(Int64.min)])
        compare("kk_nullable_primitive_eq", boxedULongHighBit, null, 1)
        compare("kk_nullable_primitive_eq", boxedULongHighBit, int(Int64.min), 0)
        let unboxedULongHighBit = call("kk_unbox_ulong", [boxedULongHighBit])
        compare("kk_nullable_primitive_eq", call("kk_op_add", [unboxedULongHighBit, int(1)]), int(Int64.min + 1), 0)

        let counterClassID = int(7_001)
        let otherClassID = int(7_002)
        let counterOne = call("kk_tag_value_class_box", [int(1), counterClassID])
        let counterOneCopy = call("kk_tag_value_class_box", [int(1), counterClassID])
        let counterTwo = call("kk_tag_value_class_box", [int(2), counterClassID])
        let otherCounterOne = call("kk_tag_value_class_box", [int(1), otherClassID])
        compare("kk_nullable_primitive_eq", counterOne, counterOneCopy, 0)
        compare("kk_nullable_primitive_eq", counterOne, counterTwo, 0)
        compare("kk_nullable_primitive_eq", counterOne, otherCounterOne, 0)
        let boxedNullCounter = call("kk_value_class_box", [null, counterClassID])
        let boxedNullCounterCopy = call("kk_value_class_box", [null, counterClassID])
        compare("kk_nullable_primitive_eq", boxedNullCounter, null, 1)
        compare("kk_nullable_primitive_eq", boxedNullCounter, boxedNullCounterCopy, 0)
        let retaggedCounter = call("kk_tag_value_class_box", [counterOne, counterClassID])
        compare("kk_nullable_primitive_eq", counterOne, retaggedCounter, 0)
        let unboxedCounter = call("kk_value_class_unbox", [counterOne, counterClassID])
        compare("kk_nullable_primitive_eq", unboxedCounter, int(1), 0)

        let boxedNegativeZeroDouble = call("kk_box_double_nonnull", [int(Int64(bitPattern: Double(-0.0).bitPattern))])
        let boxedPositiveZeroDouble = call("kk_box_double_nonnull", [int(0)])
        compare("kk_nullable_primitive_eq", boxedNegativeZeroDouble, boxedPositiveZeroDouble, 0)
        compare("kk_nullable_primitive_ne", boxedNegativeZeroDouble, boxedPositiveZeroDouble, 0)
        let boxedDoubleNaNOne = call("kk_box_double_nonnull", [doubleNaNBits])
        let boxedDoubleNaNTwo = call("kk_box_double_nonnull", [int(Int64(bitPattern: 0x7ff8_0000_0000_0001))])
        compare("kk_nullable_primitive_eq", boxedDoubleNaNOne, boxedDoubleNaNTwo, 0)

        let boxedNegativeZeroFloat = call("kk_box_float", [int(Int64(Float(-0.0).bitPattern))])
        let boxedPositiveZeroFloat = call("kk_box_float", [int(0)])
        compare("kk_nullable_primitive_eq", boxedNegativeZeroFloat, boxedPositiveZeroFloat, 0)
        let boxedFloatNaNOne = call("kk_box_float", [floatNaNBits])
        let boxedFloatNaNTwo = call("kk_box_float", [int(Int64(0x7fc0_0001))])
        compare("kk_nullable_primitive_eq", boxedFloatNaNOne, boxedFloatNaNTwo, 0)

        let addressPayload = int(4096)
        let taggedAddressPayload = call("kk_value_class_box_primitive", [
            addressPayload, counterClassID, int(0), int(0),
        ])
        let taggedAddressPayloadCopy = call("kk_value_class_box_primitive", [
            int(4096), counterClassID, int(0), int(1),
        ])
        let taggedMinimumPayload = call("kk_value_class_box_primitive", [
            null, counterClassID, int(0), int(0),
        ])
        compare("kk_nullable_primitive_eq", taggedAddressPayload, taggedAddressPayloadCopy, 0)
        compare("kk_nullable_primitive_eq", taggedAddressPayload, taggedMinimumPayload, 0)

        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try runUnderNode(try emit(module, entry: mainSymbol))
        #expect(run?.status == 0, "Node stderr: \(run?.stderr ?? "")")
        #expect(run?.stdout == "1\n0\n0\n1\n1\n0\n1\n0\n0\n1\n0\n1\n0\n1\n1\n0\n1\n0\n1\n0\n0\n1\n1\n1\n0\n1\n1\n1\n0\n0\n0\n1\n1\n1\n0\n1\n1\n0\n1\n1\n0\n")
    }

    @Test
    func arrayOfNullsUsesErasedNullWithoutChangingZeroElements() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        var body: [KIRInstruction] = []
        func call(_ name: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false))
            return result
        }
        func readAndPrint(_ array: KIRExprID, _ index: Int64) {
            let value = call("kk_array_get", [array, int(index)])
            let text = call("kk_any_to_string", [value, int(1)])
            body.append(println(interner.intern("__kk_println_raw"), text))
        }

        let empty = call("kk_array_of_nulls", [int(2)])
        readAndPrint(empty, 0)
        _ = call("kk_array_set", [empty, int(0), int(0)])
        readAndPrint(empty, 0)
        readAndPrint(empty, 1)
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let declID = arena.appendDecl(.function(main))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let run = try #require(try runUnderNode(emit(module, entry: mainSymbol)))
        #expect(run.status == 0, "Node stderr: \(run.stderr)")
        #expect(run.stdout == "null\n0\nnull\n")
    }

}
