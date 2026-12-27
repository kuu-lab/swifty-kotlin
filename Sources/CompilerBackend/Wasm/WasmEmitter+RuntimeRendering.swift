import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitPrintAnyBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        newline: Bool,
        stringificationTag: Int64) {
        code.localGet(0)
        code.i64Const(stringificationTag)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        code.localSet(0)
        emitPrintBody(&code, ctx: ctx, newline: newline)
    }

    static func emitPrintlnEmptyBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let closedGlobal = ctx.module.addGlobal(
            initialValue: 0, name: consoleClosedGlobalName(fd: 1)
        )
        code.globalGet(closedGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i32Const(Int32(L.iovecAddress))
        code.i32Const(Int32(L.newlineAddress))
        code.i32Store()
        code.i32Const(Int32(L.iovecAddress + 4))
        code.i32Const(1)
        code.i32Store()
        emitFDWrite(&code, ctx: ctx)
        code.i64Const(0)
    }

    static func emitCharToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let buf = argumentCount, len = argumentCount + 1
        code.i64Const(4)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.localGet(0)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(0x800)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.i64Const(2)
        code.elseBranch()
        code.i64Const(3)
        code.end()
        code.end()
        code.localSet(len)
        code.localGet(buf)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(len)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        code.localGet(len)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0xC0)
        code.localGet(0)
        code.i64Const(6)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Or)
        code.elseBranch()
        code.i64Const(0xE0)
        code.localGet(0)
        code.i64Const(12)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Or)
        code.end()
        code.end()
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.localGet(len)
        code.i64Const(2)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(buf)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(1)
        code.op(WasmOpcode.i32Add)
        code.localGet(len)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(6)
        code.op(WasmOpcode.i64ShrU)
        code.end()
        code.i64Const(0x3F)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.end()
        code.localGet(len)
        code.i64Const(3)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(buf)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(2)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.i64Const(0x3F)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.end()
        code.localGet(buf)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
    }

    enum CollectionToStringMode {
        case list, map
    }

    static func emitCollectionToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        mode: CollectionToStringMode,
        argumentCount: Int
    ) {
        let it = argumentCount, res = argumentCount + 1
        let i = argumentCount + 2, e = argumentCount + 3
        let isMap = mode == .map
        if isMap {
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_map_iterator", 1)
            code.localSet(it)
            emitLiteralString(&code, ctx: ctx, "{")
        } else {
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
            code.localSet(it)
            emitLiteralString(&code, ctx: ctx, "[")
        }
        code.localSet(res)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(it)
        code.call(ctx.emittedHelperIndex(
            for: isMap ? "__kk_mutable_map_iterator_hasNext" : "kk_iterator_hasNext",
            argumentCount: 1
        ))
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(res)
        emitLiteralString(&code, ctx: ctx, ", ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.end()
        code.localGet(it)
        code.call(ctx.emittedHelperIndex(
            for: isMap ? "__kk_mutable_map_iterator_next" : "kk_iterator_next",
            argumentCount: 1
        ))
        code.localSet(e)
        if isMap {
            code.localGet(res)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_first", 1)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, "=")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localSet(res)
        } else {
            code.localGet(res)
            code.localGet(e)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localSet(res)
        }
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(res)
        emitLiteralString(&code, ctx: ctx, isMap ? "}" : "]")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    /// `0` literal and the Int64.min sentinel spell Kotlin `null` — normalize
    /// either to 0 before delegating to `__kk_wasm_elem_eq`, which covers
    /// identity, raw scalars, and structural string equality. Mirrors the
    /// sentinel guess in native `runtimeValuesEqual`.
    static func emitStructuralEqBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        negate: Bool) {
        for arg in [0, 1] {
            code.localGet(arg)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.i64Const(0)
            code.elseBranch()
            code.localGet(arg)
            code.end()
        }
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        if negate {
            code.i64Const(1)
            code.op(WasmOpcode.i64Xor)
        }
    }

    static func emitNullablePrimitiveEqualityBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        negate: Bool
    ) {
        code.localGet(2)
        code.i64Const(2)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        emitNullableFloatingPrimitiveEqualityBody(&code, ctx: ctx, negate: negate)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.end()
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(0)
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()
        code.end()

        emitNullableLongBoundaryBoxEquality(&code, ctx: ctx, negate: negate)

        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
    }

    private static func emitNullableLongBoundaryBoxEquality(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        negate: Bool
    ) {
        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.Long"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.ULong"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
    }

    private static func emitNullableFloatingPrimitiveEqualityBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        negate: Bool
    ) {
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(2)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.localGet(2)
        code.i64Const(5)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf(result: .i64)
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(2)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.localGet(2)
        code.i64Const(5)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.i64Const(0)
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()

        for local in [0, 1] {
            emitRejectNonFloatingBox(&code, ctx: ctx, valueLocal: local, negate: negate)
        }

        code.localGet(2)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.localGet(2)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitFloatingBoxBitPattern(&code, ctx: ctx, valueLocal: 0)
        code.op(WasmOpcode.f64ReinterpretI64)
        emitFloatingBoxBitPattern(&code, ctx: ctx, valueLocal: 1)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Eq)
        code.i64ExtendFromComparison()
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
        code.op(WasmOpcode.return)
        code.end()

        emitFloatingBoxBitPattern(&code, ctx: ctx, valueLocal: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.f32ReinterpretI32)
        emitFloatingBoxBitPattern(&code, ctx: ctx, valueLocal: 1)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.f32ReinterpretI32)
        code.op(WasmOpcode.f32Eq)
        code.i64ExtendFromComparison()
        emitNullablePrimitiveEqualityNegation(&code, negate: negate)
    }

    private static func emitRejectNonFloatingBox(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        valueLocal: Int,
        negate: Bool
    ) {
        code.localGet(valueLocal)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(valueLocal)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(valueLocal)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.i64Const(negate ? 1 : 0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
    }

    private static func emitFloatingBoxBitPattern(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        valueLocal: Int
    ) {
        code.localGet(valueLocal)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(valueLocal)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(valueLocal)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: 16)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: valueLocal, byteOffset: 16)
        code.elseBranch()
        code.localGet(valueLocal)
        code.end()
        code.end()
        code.elseBranch()
        code.localGet(valueLocal)
        code.end()
    }

    private static func emitNullablePrimitiveEqualityNegation(
        _ code: inout WasmCode,
        negate: Bool
    ) {
        guard negate else { return }
        code.i64Const(0)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
    }

    static func emitPairToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext) {
        emitLiteralString(&code, ctx: ctx, "(")
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_first", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ", ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ")")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitEntryToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext) {
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_first", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitLiteralString(&code, ctx: ctx, "=")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitRangeToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let t = argumentCount, res = argumentCount + 1, progression = argumentCount + 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(t)
        func endpoint(_ slot: Int64) {
            code.localGet(t)
            code.i64Const(stableNominalTypeID("kotlin.ranges.CharRange"))
            code.op(WasmOpcode.i64Eq)
            code.localGet(t)
            code.i64Const(stableNominalTypeID("kotlin.ranges.CharProgression"))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: slot)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: slot)
            code.localGet(t)
            code.i64Const(stableNominalTypeID("kotlin.ranges.IntRange"))
            code.op(WasmOpcode.i64Eq)
            code.localGet(t)
            code.i64Const(stableNominalTypeID("kotlin.ranges.IntProgression"))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i64)
            code.i64Const(14) // raw signed Int endpoint
            code.elseBranch()
            code.i64Const(1) // retain the existing Long representation
            code.end()
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            code.end()
        }
        let progressionNames = [
            "kotlin.ranges.IntProgression",
            "kotlin.ranges.LongProgression",
            "kotlin.ranges.CharProgression",
        ]
        for (index, name) in progressionNames.enumerated() {
            code.localGet(t)
            code.i64Const(stableNominalTypeID(name))
            code.op(WasmOpcode.i64Eq)
            if index != 0 { code.op(WasmOpcode.i32Or) }
        }
        code.i64ExtendFromComparison()
        code.localSet(progression)
        endpoint(L.pairFirstOffset)
        code.localGet(progression)
        code.i64Truthy()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, " downTo ")
        code.elseBranch()
        emitLiteralString(&code, ctx: ctx, "..")
        code.end()
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        endpoint(L.pairSecondOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.localGet(progression)
        code.i64Truthy()
        code.openIf()
        code.localGet(res)
        emitLiteralString(&code, ctx: ctx, " step ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Sub)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.end()
        // The progression flag is dead after entering this branch. Reuse
        // its local for the magnitude, retaining the old route for a raw
        // out-of-contract Int.MIN_VALUE step (magnitude > Int.MAX_VALUE).
        code.localTee(progression)
        code.localGet(t)
        code.i64Const(stableNominalTypeID("kotlin.ranges.IntProgression"))
        code.op(WasmOpcode.i64Eq)
        code.localGet(t)
        code.i64Const(stableNominalTypeID("kotlin.ranges.CharProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(progression)
        code.i64Const(Int64(Int32.max))
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.i64Const(14) // raw signed Int step magnitude
        code.elseBranch()
        code.i64Const(1)
        code.end()
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.end()
        code.localGet(res)
    }

    static func emitIndexedValueToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext) {
        emitLiteralString(&code, ctx: ctx, "IndexedValue(index=")
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_first", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ", value=")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ")")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitArrayIdentityToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(1)
        // KUU-4001: JVM Object.toString() on an array spells the class name
        // as a descriptor (`[I`, `[Ljava.lang.Object;`). Wasm arrays carry no
        // component slot, so the generic Array typeID falls back to Object[]
        // and unsigned arrays spell their signed storage's descriptor.
        let names: [(Int64, String)] = [
            (L.arrayTypeID, "[Ljava.lang.Object;"),
            (stableNominalTypeID("kotlin.Array"), "[Ljava.lang.Object;"),
            (stableNominalTypeID("kotlin.IntArray"), "[I"),
            (stableNominalTypeID("kotlin.LongArray"), "[J"),
            (stableNominalTypeID("kotlin.DoubleArray"), "[D"),
            (stableNominalTypeID("kotlin.FloatArray"), "[F"),
            (stableNominalTypeID("kotlin.CharArray"), "[C"),
            (stableNominalTypeID("kotlin.BooleanArray"), "[Z"),
            (stableNominalTypeID("kotlin.ByteArray"), "[B"),
            (stableNominalTypeID("kotlin.ShortArray"), "[S"),
            (stableNominalTypeID("kotlin.UByteArray"), "[B"),
            (stableNominalTypeID("kotlin.UShortArray"), "[S"),
            (stableNominalTypeID("kotlin.UIntArray"), "[I"),
            (stableNominalTypeID("kotlin.ULongArray"), "[J"),
        ]
        for (tidValue, name) in names {
            code.localGet(1)
            code.i64Const(tidValue)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, name)
            code.elseBranch()
        }
        code.i64Const(0)
        for _ in names { code.end() }
        code.localSet(2)
        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(8)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(3)
        code.localGet(0)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        code.localSet(4)
        code.i64Const(0)
        code.localSet(5)
        code.openBlock()
        code.openLoop()
        code.localGet(5)
        code.i64Const(8)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(4)
        code.i64Const(28)
        code.localGet(5)
        code.i64Const(4)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(15)
        code.op(WasmOpcode.i64And)
        code.localSet(6)
        code.localGet(6)
        code.i64Const(10)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.localGet(6)
        code.i64Const(48)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.localGet(6)
        code.i64Const(87)
        code.op(WasmOpcode.i64Add)
        code.end()
        code.localSet(7)
        code.localGet(3)
        code.localGet(5)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(7)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8(offset: 0)
        code.localGet(5)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(5)
        code.br(0)
        code.end()
        code.end()
        code.localGet(3)
        code.i64Const(8)
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
        code.localSet(4)
        code.localGet(2)
        emitLiteralString(&code, ctx: ctx, "@")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(4)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }
}
