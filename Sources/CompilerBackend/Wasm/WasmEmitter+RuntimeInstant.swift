import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitInstantReceiverGuard(
        _ code: inout WasmCode, ctx: WasmModuleContext, receiver: Int
    ) {
        // A valid Instant is the nominal four-slot object used by the
        // existing WASI clock bridge. Never interpret a scalar as a box.
        code.localGet(receiver)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(receiver)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: receiver, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.time.Instant"))
        code.op(WasmOpcode.i64Ne)
        emitLoadAt(&code, baseLocal: receiver, byteOffset: L.metaOffset)
        code.i64Const(4)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    static func emitInstantFromEpochSecondsBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let adjustment = 2, nanos = 3, result = 4
        let scale: Int64 = 1_000_000_000
        // Bounds mirror the source companion and runtimeNormalizeInstantEpochSeconds.
        let minSecond: Int64 = -31_557_014_167_219_200
        let maxSecond: Int64 = 31_556_889_864_403_199
        code.localGet(1)
        code.i64Const(scale)
        code.op(WasmOpcode.i64DivS)
        code.localSet(adjustment)
        code.localGet(1)
        code.i64Const(scale)
        code.op(WasmOpcode.i64RemS)
        code.localSet(nanos)
        code.localGet(nanos)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(adjustment)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(adjustment)
        code.localGet(nanos)
        code.i64Const(scale)
        code.op(WasmOpcode.i64Add)
        code.localSet(nanos)
        code.end()

        // The quotient is bounded to about +/-9.3 billion. Both shifted
        // Instant bounds fit in i64, even when the input seconds do not.
        // Decide clamping before adding to avoid signed overflow.
        code.localGet(0)
        code.i64Const(minSecond)
        code.localGet(adjustment)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.i64Const(minSecond)
        code.localSet(0)
        code.i64Const(0)
        code.localSet(nanos)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(maxSecond)
        code.localGet(adjustment)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.i64Const(maxSecond)
        code.localSet(0)
        code.i64Const(scale - 1)
        code.localSet(nanos)
        code.elseBranch()
        code.localGet(0)
        code.localGet(adjustment)
        code.op(WasmOpcode.i64Add)
        code.localSet(0)
        code.end()
        code.end()

        code.i64Const(4)
        code.i64Const(stableNominalTypeID("kotlin.time.Instant"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(result)
        emitStoreAt(&code, baseLocal: result, byteOffset: L.instantEpochSecondsOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: result, byteOffset: L.instantNanoOfSecondOffset, valueLocal: nanos)
        code.localGet(result)
    }

    static func emitInstantFromEpochMillisBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.i64Const(1_000)
        code.op(WasmOpcode.i64DivS)
        code.localGet(0)
        code.i64Const(1_000)
        code.op(WasmOpcode.i64RemS)
        code.i64Const(1_000_000)
        code.op(WasmOpcode.i64Mul)
        emitHelperCall(&code, ctx: ctx, "kk_instant_from_epoch_seconds", 2)
    }

    static func emitInstantCompareBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 0)
        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 1)
        for offset in [L.instantEpochSecondsOffset, L.instantNanoOfSecondOffset] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            code.i64Const(-1)
            code.op(WasmOpcode.return)
            code.end()
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64GtS)
            code.openIf()
            code.i64Const(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(0)
    }

    static func emitInstantUntilBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let seconds = 2, nanos = 3
        let millis = seconds
        let maxMillis = Int64.max / 2
        let maxNanosInMillis: Int64 = 4_611_686_018_426
        let nanosPerMilli: Int64 = 1_000_000

        func returnInfinityOutside(_ limit: Int64, local: Int) {
            code.localGet(local)
            code.i64Const(limit)
            code.op(WasmOpcode.i64GtS)
            code.returnIf(Int64.max)
            code.localGet(local)
            code.i64Const(-limit)
            code.op(WasmOpcode.i64LtS)
            code.returnIf(-Int64.max + 2)
        }

        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 0)
        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 1)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.instantEpochSecondsOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.instantEpochSecondsOffset)
        code.op(WasmOpcode.i64Sub)
        code.localSet(seconds)
        returnInfinityOutside(maxMillis / 1_000, local: seconds)

        emitLoadAt(&code, baseLocal: 1, byteOffset: L.instantNanoOfSecondOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.instantNanoOfSecondOffset)
        code.op(WasmOpcode.i64Sub)
        code.localSet(nanos)
        code.localGet(seconds)
        code.i64Const(1_000)
        code.op(WasmOpcode.i64Mul)
        code.localGet(nanos)
        code.i64Const(nanosPerMilli)
        code.op(WasmOpcode.i64DivS)
        code.op(WasmOpcode.i64Add)
        code.localSet(millis)
        returnInfinityOutside(maxMillis, local: millis)

        code.localGet(millis)
        code.i64Const(-maxNanosInMillis)
        code.op(WasmOpcode.i64GeS)
        code.localGet(millis)
        code.i64Const(maxNanosInMillis)
        code.op(WasmOpcode.i64LeS)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.localGet(millis)
        code.i64Const(nanosPerMilli)
        code.op(WasmOpcode.i64Mul)
        code.localGet(nanos)
        code.i64Const(nanosPerMilli)
        code.op(WasmOpcode.i64RemS)
        code.op(WasmOpcode.i64Add)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.elseBranch()
        code.localGet(millis)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(1)
        code.op(WasmOpcode.i64Or)
        code.end()
    }

    private static func emitUnboxInstantDuration(
        _ code: inout WasmCode, ctx: WasmModuleContext, duration: Int
    ) {
        emitIsHeapObject(&code, ctx: ctx, valueLocal: duration)
        code.openIf()
        emitLoadAt(&code, baseLocal: duration, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.time.Duration"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: duration, byteOffset: L.metaOffset)
        code.i64Const(3)
        code.op(WasmOpcode.i64Ne)
        emitLoadAt(&code, baseLocal: duration, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: duration, byteOffset: L.valueClassBoxPayloadOffset)
        code.localSet(duration)
        code.end()
        code.end()
    }

    static func emitInstantDurationBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, subtract: Bool
    ) {
        let duration = 1, unitsPerSecond = 2
        let nanosPerSecond: Int64 = 1_000_000_000
        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 0)
        emitUnboxInstantDuration(&code, ctx: ctx, duration: duration)
        for infinity in [Int64.max, -Int64.max + 2] {
            code.localGet(duration)
            code.i64Const(infinity)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const((infinity > 0) != subtract ? Int64.max : Int64.min)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_instant_from_epoch_seconds", 2)
            code.op(WasmOpcode.return)
            code.end()
        }

        code.localGet(duration)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(nanosPerSecond)
        code.elseBranch()
        code.i64Const(1_000)
        code.end()
        code.localSet(unitsPerSecond)
        code.localGet(duration)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrS)
        code.localSet(duration)

        emitLoadAt(&code, baseLocal: 0, byteOffset: L.instantEpochSecondsOffset)
        code.localGet(duration)
        code.localGet(unitsPerSecond)
        code.op(WasmOpcode.i64DivS)
        code.op(subtract ? WasmOpcode.i64Sub : WasmOpcode.i64Add)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.instantNanoOfSecondOffset)
        code.localGet(duration)
        code.localGet(unitsPerSecond)
        code.op(WasmOpcode.i64RemS)
        code.i64Const(nanosPerSecond)
        code.localGet(unitsPerSecond)
        code.op(WasmOpcode.i64DivS)
        code.op(WasmOpcode.i64Mul)
        code.op(subtract ? WasmOpcode.i64Sub : WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "kk_instant_from_epoch_seconds", 2)
    }

    static func emitInstantDistantPredicateBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, distantPast: Bool
    ) {
        emitInstantReceiverGuard(&code, ctx: ctx, receiver: 0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.instantEpochSecondsOffset)
        // Match the native Instant predicate boundaries (the exclusive
        // past cutoff is one second after DISTANT_PAST).
        code.i64Const(distantPast ? -3_217_862_419_200 : 3_093_527_980_800)
        code.op(distantPast ? WasmOpcode.i64LtS : WasmOpcode.i64GeS)
        code.i64ExtendFromComparison()
    }
}
