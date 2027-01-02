import Foundation
import CompilerCore
import RuntimeABI

extension WasmRuntimeHelpers {
    static func rangeBoxTypeID(for name: String) -> Int64 {
        stableNominalTypeID(wasmRangeBoxNominalNameWithLean(name))
    }

    static func emitRangeBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        objectLocal: Int,
        intRange: Bool = false,
        unsignedBounds: Bool = false,
        emitFirst: (inout WasmCode) -> Void,
        emitLast: (inout WasmCode) -> Void,
        emitStep: (inout WasmCode) -> Void
    ) {
        emitRangeBoxBody(
            &code, ctx: ctx,
            emitTypeID: { $0.i64Const(typeID) },
            objectLocal: objectLocal, intRange: intRange, unsignedBounds: unsignedBounds,
            emitFirst: emitFirst, emitLast: emitLast, emitStep: emitStep
        )
    }

    private static func emitRangeBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        emitTypeID: (inout WasmCode) -> Void,
        objectLocal: Int,
        intRange: Bool = false,
        unsignedBounds: Bool = false,
        emitFirst: (inout WasmCode) -> Void,
        emitLast: (inout WasmCode) -> Void,
        emitStep: (inout WasmCode) -> Void
    ) {
        code.i64Const(5)
        emitTypeID(&code)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objectLocal)
        if intRange {
            emitStoreAtConst(&code, baseLocal: objectLocal, byteOffset: L.metaOffset, value: L.intRangeBoxMarker)
        }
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

    static func emitIntRangeBoxProbe(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(40)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.i64Const(L.intRangeBoxMarker)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.IntRange"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        code.i64Const(L.nullSentinel)
    }

    static func emitFloatingRangeConstructor(
        _ code: inout WasmCode, ctx: WasmModuleContext,
        argumentCount: Int, wide: Bool, exclusive: Bool
    ) {
        let objectLocal = argumentCount
        let tag = wide
            ? (exclusive ? L.openDoubleRangeTypeID : L.closedDoubleRangeTypeID)
            : (exclusive ? L.openFloatRangeTypeID : L.closedFloatRangeTypeID)
        code.i64Const(5)
        code.i64Const(tag)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objectLocal)
        for (argument, offset) in [(0, Int64(16)), (1, Int64(24))] {
            emitAddress(&code, baseLocal: objectLocal, byteOffset: offset)
            emitFloatingRangeNumericOperand(&code, ctx: ctx, local: argument, wide: wide)
            if !wide {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.i64ExtendI32U)
            }
            code.i64Store(offset: 0)
        }
        emitStoreAtConst(&code, baseLocal: objectLocal, byteOffset: 32, value: exclusive ? 1 : 0)
        code.localGet(objectLocal)
    }

    /// A scalar, null sentinel, or unrecognized object must not have its
    /// header or range slots blindly dereferenced by the interface probes.
    private static func emitFloatingRangeTypeTag(_ code: inout WasmCode, ctx: WasmModuleContext, local: Int) {
        code.localGet(local)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.localGet(local)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(local)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
        code.elseBranch()
        code.i64Const(0)
        code.end()
    }

    /// Native range bridges accept raw words as well as boxed Float/Double
    /// values. Preserve the alternate boxed width conversion too; raw words
    /// continue to use the standard Wasm numeric unboxing convention.
    private static func emitFloatingRangeNumericOperand(
        _ code: inout WasmCode, ctx: WasmModuleContext, local: Int, wide: Bool
    ) {
        emitFloatingRangeTypeTag(&code, ctx: ctx, local: local)
        code.i64Const(stableNominalTypeID(wide ? "kotlin.Float" : "kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: local, byteOffset: 16)
        if wide {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f64PromoteF32)
            code.op(WasmOpcode.i64ReinterpretF64)
        } else {
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f32DemoteF64)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        }
        code.elseBranch()
        code.localGet(local)
        emitHelperCall(&code, ctx: ctx, wide ? "__kk_wasm_unbox_double" : "__kk_wasm_unbox_float", 1)
        code.end()
    }

    private static func emitFloatingRangeTagCheck(
        _ code: inout WasmCode, tagLocal: Int, wide: Bool, closedOnly: Bool
    ) {
        code.localGet(tagLocal)
        code.i64Const(wide ? L.closedDoubleRangeTypeID : L.closedFloatRangeTypeID)
        code.op(WasmOpcode.i64Eq)
        if !closedOnly {
            code.localGet(tagLocal)
            code.i64Const(wide ? L.openDoubleRangeTypeID : L.openFloatRangeTypeID)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
        }
    }

    private static func emitFloatingRangeComparison(
        _ code: inout WasmCode, wide: Bool, strict: Bool,
        lhs: (inout WasmCode) -> Void, rhs: (inout WasmCode) -> Void
    ) {
        func emitOperand(_ code: inout WasmCode, _ operand: (inout WasmCode) -> Void) {
            operand(&code)
            if wide {
                code.op(WasmOpcode.f64ReinterpretI64)
            } else {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
            }
        }
        emitOperand(&code, lhs)
        emitOperand(&code, rhs)
        code.op(wide ? (strict ? WasmOpcode.f64Lt : WasmOpcode.f64Le)
                     : (strict ? WasmOpcode.f32Lt : WasmOpcode.f32Le))
    }

    static func emitFloatingRangeQuery(
        _ code: inout WasmCode, ctx: WasmModuleContext, name: String, argumentCount: Int
    ) {
        let probe = name.hasSuffix("_or_null")
        let endpoint = name == "__kk_floating_range_endpoint_or_null"
        let tagLocal = argumentCount
        let valueLocal = argumentCount + 1
        emitFloatingRangeTypeTag(&code, ctx: ctx, local: 0)
        code.localSet(tagLocal)

        func emitOpenTagCheck(_ code: inout WasmCode, wide: Bool) {
            code.localGet(tagLocal)
            code.i64Const(wide ? L.openDoubleRangeTypeID : L.openFloatRangeTypeID)
            code.op(WasmOpcode.i64Eq)
        }

        func emitSelectorCheck(_ code: inout WasmCode, _ selector: RuntimeFloatingRangeEndpointSelector) {
            code.localGet(1)
            code.i64Const(Int64(selector.rawValue))
            code.op(WasmOpcode.i64Eq)
        }

        func emitProbeTagCheck(_ code: inout WasmCode, wide: Bool) {
            emitFloatingRangeTagCheck(&code, tagLocal: tagLocal, wide: wide, closedOnly: endpoint)
            if endpoint {
                // Closed tags keep every legacy selector. An open tag is
                // eligible only for the two explicitly reserved open codes.
                emitOpenTagCheck(&code, wide: wide)
                emitSelectorCheck(&code, .openStart)
                emitSelectorCheck(&code, .openEndExclusive)
                code.op(WasmOpcode.i32Or)
                code.op(WasmOpcode.i32And)
                code.op(WasmOpcode.i32Or)
            }
        }

        func emitQuery(_ code: inout WasmCode, wide: Bool) {
            let loadStart: (inout WasmCode) -> Void = {
                emitLoadAt(&$0, baseLocal: 0, byteOffset: 16)
            }
            let loadEnd: (inout WasmCode) -> Void = {
                emitLoadAt(&$0, baseLocal: 0, byteOffset: 24)
            }
            if endpoint {
                emitSelectorCheck(&code, .closedStart)
                emitOpenTagCheck(&code, wide: wide)
                emitSelectorCheck(&code, .openStart)
                code.op(WasmOpcode.i32And)
                code.op(WasmOpcode.i32Or)
                code.openIf(result: .i64)
                loadStart(&code)
                code.elseBranch()
                loadEnd(&code)
                code.end()
                emitHelperCall(&code, ctx: ctx, wide ? "__kk_wasm_box_double" : "__kk_wasm_box_float", 1)
            } else if name.hasSuffix("_start") {
                loadStart(&code)
            } else if name.hasSuffix("_endInclusive") {
                loadEnd(&code)
            } else if name.contains("_contains") {
                emitFloatingRangeNumericOperand(&code, ctx: ctx, local: 1, wide: wide)
                code.localSet(valueLocal)
                let loadValue: (inout WasmCode) -> Void = { $0.localGet(valueLocal) }
                emitFloatingRangeComparison(&code, wide: wide, strict: false, lhs: loadStart, rhs: loadValue)
                emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
                code.i64Truthy()
                code.openIf(result: .i32)
                emitFloatingRangeComparison(&code, wide: wide, strict: true, lhs: loadValue, rhs: loadEnd)
                code.elseBranch()
                emitFloatingRangeComparison(&code, wide: wide, strict: false, lhs: loadValue, rhs: loadEnd)
                code.end()
                code.op(WasmOpcode.i32And)
                code.i64ExtendFromComparison()
            } else if name.contains("_isEmpty") {
                emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
                code.i64Truthy()
                code.openIf(result: .i32)
                emitFloatingRangeComparison(&code, wide: wide, strict: true, lhs: loadStart, rhs: loadEnd)
                code.elseBranch()
                emitFloatingRangeComparison(&code, wide: wide, strict: false, lhs: loadStart, rhs: loadEnd)
                code.end()
                // Negate the ordered comparison (rather than using > or >=)
                // so any NaN endpoint correctly makes the range empty.
                code.op(WasmOpcode.i32Eqz)
                code.i64ExtendFromComparison()
            } else {
                emitFloatingRangeComparison(
                    &code, wide: wide, strict: false,
                    lhs: { emitFloatingRangeNumericOperand(&$0, ctx: ctx, local: 1, wide: wide) },
                    rhs: { emitFloatingRangeNumericOperand(&$0, ctx: ctx, local: 2, wide: wide) }
                )
                code.i64ExtendFromComparison()
            }
        }

        if probe {
            emitProbeTagCheck(&code, wide: true)
            code.openIf(result: .i64)
            emitQuery(&code, wide: true)
            code.elseBranch()
            emitProbeTagCheck(&code, wide: false)
            code.openIf(result: .i64)
            emitQuery(&code, wide: false)
            code.elseBranch()
            code.i64Const(L.nullSentinel)
            code.end()
            code.end()
        } else {
            let wide = name.contains("double")
            emitFloatingRangeTagCheck(&code, tagLocal: tagLocal, wide: wide, closedOnly: false)
            code.op(WasmOpcode.i32Eqz)
            code.openIf()
            // Match the Native bridge's hard failure for a wrong runtime box.
            code.op(WasmOpcode.unreachable)
            code.end()
            emitQuery(&code, wide: wide)
        }
    }

    static func emitRangeHasNextExpr(
        _ code: inout WasmCode,
        unsignedBounds: Bool,
        currentLocal: Int? = nil,
        stepLocal: Int? = nil
    ) {
        if let stepLocal {
            code.localGet(stepLocal)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        }
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        if let currentLocal {
            code.localGet(currentLocal)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(unsignedBounds ? WasmOpcode.i64LeU : WasmOpcode.i64LeS)
        code.elseBranch()
        if let stepLocal {
            code.localGet(stepLocal)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        }
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        if let currentLocal {
            code.localGet(currentLocal)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        }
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
        // All the integer/Char progression step checks have the same
        // Kotlin diagnostic. A rejected step is nonpositive, so it cannot
        // be a positive heap address; preserve the raw Long.MIN sentinel.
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
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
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

    /// Advance a signed range traversal after consuming the current value.
    /// The native runtime stops at the last element or on arithmetic overflow.
    /// Both callers are inside the traversal loop nested in its exit block.
    private static func emitSignedRangeAdvanceOrBreak(
        _ code: inout WasmCode, current: Int, next: Int,
        emitStep: (inout WasmCode) -> Void
    ) {
        code.localGet(current)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64Eq)
        code.brIf(1)
        code.localGet(current)
        emitStep(&code)
        code.op(WasmOpcode.i64Add)
        code.localSet(next)
        emitStep(&code)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(next)
        code.localGet(current)
        code.op(WasmOpcode.i64LtS)
        code.elseBranch()
        code.localGet(next)
        code.localGet(current)
        code.op(WasmOpcode.i64GtS)
        code.end()
        code.brIf(1)
        code.localGet(next)
        code.localSet(current)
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
        let next = argumentCount + 6
        // A wasm32 array cannot contain more than this many i64 words,
        // even before accounting for the current heap and the list object.
        let maximumArrayWords: Int64 = ((1 << 32) - 16) / 8
        func finishCount(_ code: inout WasmCode) {
            // Check the quotient before adding one: a full signed Long range
            // would otherwise wrap its 2^64 cardinality to zero. This raw
            // nonthrowing materialization ABI traps before allocating.
            code.localTee(count)
            code.i64Const(maximumArrayWords)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            code.localGet(count)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
        }
        // Endpoint distance is unsigned once the signed progression direction is validated.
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
        code.op(WasmOpcode.i64DivU)
        finishCount(&code)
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
        code.op(WasmOpcode.i64DivU)
        finishCount(&code)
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
        emitRangeHasNextExpr(&code, unsignedBounds: false, currentLocal: cur, stepLocal: step)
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
        emitSignedRangeAdvanceOrBreak(&code, current: cur, next: next) { $0.localGet(step) }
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
        // Distance and step magnitude are unsigned after checking signed direction.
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
        code.op(WasmOpcode.i64DivU)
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
        code.op(WasmOpcode.i64DivU)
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

    /// The exclusive bound must be representable in the original range
    /// element type, not merely in the Wasm i64 storage word.
    static func emitRangeEndExclusiveBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let tag = argumentCount, last = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(tag)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.localSet(last)
        let families: [(String, Int64)] = [
            ("Int", Int64(Int32.max)), ("Long", Int64.max),
            ("Char", 0xFFFF), ("UInt", Int64(UInt32.max)), ("ULong", -1),
        ]
        for (name, maximum) in families {
            code.localGet(tag)
            code.i64Const(stableNominalTypeID("kotlin.ranges.\(name)Range"))
            code.op(WasmOpcode.i64Eq)
            code.localGet(tag)
            code.i64Const(stableNominalTypeID("kotlin.ranges.\(name)Progression"))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i32)
            code.localGet(last)
            if name == "UInt" {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.i64ExtendI32U)
            }
            code.i64Const(maximum)
            code.op(WasmOpcode.i64Eq)
            code.elseBranch()
        }
        // A non-integer range carrier is not a valid input to this bridge.
        code.op(WasmOpcode.unreachable)
        for _ in families { code.end() }
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Cannot return the exclusive upper bound of a range that includes MAX_VALUE.")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
        code.end()
        code.localGet(last)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
    }

    static func emitRangeIsEmptyBody(_ code: inout WasmCode) {
        // ULong endpoints use the entire unsigned payload; step remains signed.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.ULongRange"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.ULongProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitRangeHasNextExpr(&code, unsignedBounds: true)
        code.op(WasmOpcode.i32Eqz)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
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
        let next = 3
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(cur)
        code.i64Const(0)
        code.localSet(sum)
        code.openBlock()
        code.openLoop()
        emitRangeHasNextExpr(&code, unsignedBounds: false, currentLocal: cur)
        code.op(WasmOpcode.i32Eqz)
        code.brIf(1)
        code.localGet(sum)
        code.localGet(cur)
        code.op(WasmOpcode.i64Add)
        code.localSet(sum)
        emitSignedRangeAdvanceOrBreak(&code, current: cur, next: next) {
            emitLoadAt(&$0, baseLocal: 0, byteOffset: 32)
        }
        code.br(0)
        code.end()
        code.end()
        // UInt progression endpoints use zero-extended i32 words. The
        // sum wraps to UInt before subsequent raw-word consumers see it.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.UIntRange"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.UIntProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(sum)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32U)
        code.op(WasmOpcode.return)
        code.end()
        // The Int overload returns a signed 32-bit word. Accumulating
        // in i64 is fine, but the final ABI result must wrap as Kotlin Int.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.IntRange"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.IntProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf(result: .i64)
        code.localGet(sum)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.elseBranch()
        code.localGet(sum)
        code.end()
    }

    static func emitRangeReversedBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let object = argumentCount
        let typeID = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(typeID)
        // Match the receiver's nominal range/progression family before
        // allocating the reversed progression. Native uses progressionKind.
        let families = ["Long", "Char", "UInt", "ULong"]
        for family in families {
            code.localGet(typeID)
            code.i64Const(stableNominalTypeID("kotlin.ranges.\(family)Range"))
            code.op(WasmOpcode.i64Eq)
            code.localGet(typeID)
            code.i64Const(stableNominalTypeID("kotlin.ranges.\(family)Progression"))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i64)
            code.i64Const(stableNominalTypeID("kotlin.ranges.\(family)Progression"))
            code.elseBranch()
        }
        code.i64Const(stableNominalTypeID("kotlin.ranges.IntProgression"))
        for _ in families { code.end() }
        code.localSet(typeID)
        emitRangeBoxBody(
            &code, ctx: ctx,
            emitTypeID: { $0.localGet(typeID) },
            objectLocal: object,
            emitFirst: { code in emitLoadAt(&code, baseLocal: 0, byteOffset: 24) },
            emitLast: { code in emitLoadAt(&code, baseLocal: 0, byteOffset: 16) },
            emitStep: { code in
                code.i64Const(0)
                emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
                code.op(WasmOpcode.i64Sub)
            }
        )
        // Unsigned range/progression constructors already publish the
        // iterable table; keep that contract for their reversed values.
        code.op(WasmOpcode.drop)
        code.localGet(typeID)
        code.i64Const(stableNominalTypeID("kotlin.ranges.UIntProgression"))
        code.op(WasmOpcode.i64Eq)
        code.localGet(typeID)
        code.i64Const(stableNominalTypeID("kotlin.ranges.ULongProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitIterableItableRegistration(
            &code, ctx: ctx, objectLocal: object,
            iteratorHelper: "__kk_uint_range_iterator",
            interfaces: [("kotlin.collections.Iterable", Int64(L.itableBlocks - 1))]
        )
        code.end()
        code.localGet(object)
    }

    static func emitRangeContainsBody(_ code: inout WasmCode) {
        // ULong range carriers store unsigned endpoint words and a signed step.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.ULongRange"))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ranges.ULongProgression"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitRangeContainsBoundsBody(&code, unsignedBounds: true)
        code.op(WasmOpcode.return)
        code.end()
        emitRangeContainsBoundsBody(&code, unsignedBounds: false)
    }

    private static func emitRangeContainsBoundsBody(_ code: inout WasmCode, unsignedBounds: Bool) {
        // Bounds use the carrier's ordering; distance and step magnitude are unsigned.
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i32)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(unsignedBounds ? WasmOpcode.i64GeU : WasmOpcode.i64GeS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(unsignedBounds ? WasmOpcode.i64LeU : WasmOpcode.i64LeS)
        code.op(WasmOpcode.i32And)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Sub)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64RemU)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i32)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(unsignedBounds ? WasmOpcode.i64LeU : WasmOpcode.i64LeS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(unsignedBounds ? WasmOpcode.i64GeU : WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32And)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64RemU)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
        code.i64ExtendFromComparison()
    }
}
