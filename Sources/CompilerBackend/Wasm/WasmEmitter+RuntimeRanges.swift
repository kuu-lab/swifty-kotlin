import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func rangeBoxTypeID(for name: String) -> Int64 {
        stableNominalTypeID(wasmRangeBoxNominalNameWithLean(name))
    }

    static func emitRangeBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        objectLocal: Int,
        unsignedBounds: Bool = false,
        emitFirst: (inout WasmCode) -> Void,
        emitLast: (inout WasmCode) -> Void,
        emitStep: (inout WasmCode) -> Void
    ) {
        code.i64Const(5)
        code.i64Const(typeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objectLocal)
        emitAddress(&code, baseLocal: objectLocal, byteOffset: 16)
        emitFirst(&code)
        code.i64Store(offset: 0)
        emitAddress(&code, baseLocal: objectLocal, byteOffset: 24)
        emitLast(&code)
        code.i64Store(offset: 0)
        emitAddress(&code, baseLocal: objectLocal, byteOffset: 32)
        emitStep(&code)
        code.i64Store(offset: 0)
        if unsignedBounds {
            // Leave lower interface slots available for ClosedRange and OpenEndRange.
            emitIterableItableRegistration(
                &code, ctx: ctx, objectLocal: objectLocal,
                iteratorHelper: "__kk_uint_range_iterator",
                interfaces: [("kotlin.collections.Iterable", Int64(L.itableBlocks - 1))]
            )
        }
        code.localGet(objectLocal)
    }

    static func emitRangeHasNextExpr(_ code: inout WasmCode, unsignedBounds: Bool) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(unsignedBounds ? WasmOpcode.i64LeU : WasmOpcode.i64LeS)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(unsignedBounds ? WasmOpcode.i64GeU : WasmOpcode.i64GeS)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
    }

    static func emitRangeForInIteratorBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        unsignedBounds: Bool
    ) {
        code.i64Const(5)
        code.i64Const(unsignedBounds ? L.unsignedRangeIteratorTypeID : L.rangeForInIteratorTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(argumentCount)
        for offset in [Int64(16), 24, 32] {
            emitAddress(&code, baseLocal: argumentCount, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            code.i64Store(offset: 0)
        }
        emitIteratorItableRegistration(
            &code, ctx: ctx, objectLocal: argumentCount,
            hasNextHelper: unsignedBounds ? "__kk_uint_range_hasNext" : "__kk_range_for_in_hasNext",
            nextHelper: unsignedBounds ? "__kk_uint_range_next" : "__kk_range_for_in_next"
        )
        code.localGet(argumentCount)
    }

    static func emitRangeForInNextBody(
        _ code: inout WasmCode,
        argumentCount: Int,
        unsignedBounds: Bool
    ) {
        let cur = argumentCount
        let cand = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(cur)
        emitRangeHasNextExpr(&code, unsignedBounds: unsignedBounds)
        code.openIf(result: .i64)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Add)
        code.localSet(cand)
        // The comparison follows the endpoint type. A UInt candidate above
        // UInt.MAX_VALUE still fits in i64 and fails the next bounds check.
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(cand)
        code.localGet(cur)
        code.op(unsignedBounds ? WasmOpcode.i64LtU : WasmOpcode.i64LtS)
        code.elseBranch()
        code.localGet(cand)
        code.localGet(cur)
        code.op(unsignedBounds ? WasmOpcode.i64GtU : WasmOpcode.i64GtS)
        code.end()
        code.openIf(result: .i64)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 32, value: 0)
        code.localGet(cur)
        code.elseBranch()
        emitStoreAt(&code, baseLocal: 0, byteOffset: 16, valueLocal: cand)
        code.localGet(cur)
        code.end()
        code.elseBranch()
        code.localGet(cur)
        code.end()
    }

    static func emitRangeStepBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int,
        unsignedBounds: Bool
    ) {
        let obj = argumentCount
        let nextStep = argumentCount + 1
        let aligned = argumentCount + 2
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LeS)
        code.openIf(result: .i64)
        if unsignedBounds {
            emitLiteralString(&code, ctx: ctx, "Step must be positive, was: ")
            code.localGet(1)
            code.i64Const(Int64.min)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, String(Int64.min))
            code.elseBranch()
            code.localGet(1)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            code.end()
            let concat = ctx.emittedHelperIndex(for: "__kk_string_concat_flat", argumentCount: 2)
            code.call(concat)
            emitLiteralString(&code, ctx: ctx, ".")
            code.call(concat)
        } else {
            emitLiteralString(&code, ctx: ctx, "Step must be positive.")
        }
        emitHelperCall(&code, ctx: ctx, "__kk_illegal_argument_exception_new_message", 1)
        code.globalSet(ctx.thrownGlobal)
        code.localGet(0)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.elseBranch()
        code.localGet(1)
        code.end()
        code.localSet(nextStep)
        let emitFirst: (inout WasmCode) -> Void = { emitLoadAt(&$0, baseLocal: 0, byteOffset: 16) }
        let emitLast: (inout WasmCode) -> Void = { emitLoadAt(&$0, baseLocal: 0, byteOffset: 24) }
        emitAlignedProgressionLast(
            &code, step: nextStep, unsignedBounds: unsignedBounds, emitFirst: emitFirst, emitLast: emitLast
        )
        code.localSet(aligned)
        emitRangeBoxBody(
            &code, ctx: ctx,
            typeID: Self.rangeBoxTypeID(for: name),
            objectLocal: obj,
            unsignedBounds: unsignedBounds,
            emitFirst: emitFirst,
            emitLast: { $0.localGet(aligned) },
            emitStep: { $0.localGet(nextStep) }
        )
        code.end()
    }

    /// Empty progressions retain their original last bound. The distance
    /// between non-empty bounds can occupy all 64 bits, so use unsigned remainder.
    private static func emitAlignedProgressionLast(
        _ code: inout WasmCode,
        step: Int,
        unsignedBounds: Bool,
        emitFirst: (inout WasmCode) -> Void,
        emitLast: (inout WasmCode) -> Void
    ) {
        code.localGet(step)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i64)
        emitFirst(&code)
        emitLast(&code)
        code.op(unsignedBounds ? WasmOpcode.i64LeU : WasmOpcode.i64LeS)
        code.openIf(result: .i64)
        emitLast(&code)
        emitLast(&code)
        emitFirst(&code)
        code.op(WasmOpcode.i64Sub)
        code.localGet(step)
        code.op(WasmOpcode.i64RemU)
        code.op(WasmOpcode.i64Sub)
        code.elseBranch()
        emitLast(&code)
        code.end()
        code.elseBranch()
        emitFirst(&code)
        emitLast(&code)
        code.op(unsignedBounds ? WasmOpcode.i64GeU : WasmOpcode.i64GeS)
        code.openIf(result: .i64)
        emitLast(&code)
        emitFirst(&code)
        emitLast(&code)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0)
        code.localGet(step)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64RemU)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        emitLast(&code)
        code.end()
        code.end()
    }

    static func emitUnsignedProgressionFromClosedRangeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let first = argumentCount - 3
        let last = first + 1
        let step = first + 2
        let aligned = argumentCount + 1
        let isUInt = name == "__kk_uint_progression_fromClosedRange"
        let minimum = isUInt ? Int64(Int32.min) : Int64.min
        let stepType = isUInt ? "Int" : "Long"
        for (invalidStep, message) in [
            (0, "Step must be non-zero."),
            (minimum, "Step must be greater than \(stepType).MIN_VALUE to avoid overflow on negation."),
        ] {
            code.localGet(step)
            code.i64Const(invalidStep)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, message)
            emitHelperCall(&code, ctx: ctx, "__kk_illegal_argument_exception_new_message", 1)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitAlignedProgressionLast(
            &code, step: step, unsignedBounds: true,
            emitFirst: { $0.localGet(first) }, emitLast: { $0.localGet(last) }
        )
        code.localSet(aligned)
        emitRangeBoxBody(
            &code, ctx: ctx,
            typeID: Self.rangeBoxTypeID(for: name),
            objectLocal: argumentCount,
            unsignedBounds: true,
            emitFirst: { $0.localGet(first) },
            emitLast: { $0.localGet(aligned) },
            emitStep: { $0.localGet(step) }
        )
    }

    static func emitRangeToListBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let arr = argumentCount
        let count = argumentCount + 1
        let cur = argumentCount + 2
        let idx = argumentCount + 3
        let listObj = argumentCount + 4
        let step = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.localSet(step)
        code.localGet(step)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LeS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Sub)
        code.localGet(step)
        code.op(WasmOpcode.i64DivS)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        code.localGet(step)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GeS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0)
        code.localGet(step)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64DivS)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.end()
        code.localSet(count)
        code.localGet(count)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(arr)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(cur)
        code.i64Const(0)
        code.localSet(idx)
        code.openBlock()
        code.openLoop()
        code.localGet(step)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LeS)
        code.elseBranch()
        code.localGet(step)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GeS)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
        code.op(WasmOpcode.i32Eqz)
        code.brIf(1)
        // arr[idx] = cur — elements sit at base + idx*8 (meta is at base-16).
        code.localGet(arr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(idx)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(cur)
        code.i64Store(offset: 0)
        code.localGet(cur)
        code.localGet(step)
        code.op(WasmOpcode.i64Add)
        code.localSet(cur)
        code.localGet(idx)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(idx)
        code.br(0)
        code.end()
        code.end()
        emitListBoxBody(
            &code, ctx: ctx,
            typeID: L.listTypeID, readOnly: true,
            arrayLocal: arr, countLocal: count, objectLocal: listObj
        )
        code.localGet(listObj)
    }

    static func emitRangeCountBody(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LeS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Sub)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64DivS)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GeS)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64DivS)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.end()
    }

    static func emitRangeIsEmptyBody(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GtS)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LtS)
        code.elseBranch()
        code.i32Const(1)
        code.end()
        code.end()
        code.i64ExtendFromComparison()
    }

    static func emitRangeSumBody(_ code: inout WasmCode) {
        let cur = 1
        let sum = 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(cur)
        code.i64Const(0)
        code.localSet(sum)
        code.openBlock()
        code.openLoop()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LeS)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GeS)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
        code.op(WasmOpcode.i32Eqz)
        code.brIf(1)
        code.localGet(sum)
        code.localGet(cur)
        code.op(WasmOpcode.i64Add)
        code.localSet(sum)
        code.localGet(cur)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Add)
        code.localSet(cur)
        code.br(0)
        code.end()
        code.end()
        code.localGet(sum)
    }

    static func emitRangeReversedBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        emitRangeBoxBody(
            &code, ctx: ctx,
            typeID: Self.stableNominalTypeID("kotlin.ranges.IntProgression"),
            objectLocal: argumentCount,
            emitFirst: { code in emitLoadAt(&code, baseLocal: 0, byteOffset: 24) },
            emitLast: { code in emitLoadAt(&code, baseLocal: 0, byteOffset: 16) },
            emitStep: { code in
                code.i64Const(0)
                emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
                code.op(WasmOpcode.i64Sub)
            }
        )
    }

    static func emitRangeContainsBody(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64GeS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64LeS)
        code.op(WasmOpcode.i32And)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Sub)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64RemS)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64LeS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32And)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64RemS)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
        code.i64ExtendFromComparison()
    }
}
