import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static func emitFpOperandBits(
        _ code: inout WasmCode,
        argLocal: Int,
        typeLocal: Int
    ) {
        code.localGet(typeLocal)
        code.i64Const(stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .f64)
        emitLoadAt(&code, baseLocal: argLocal, byteOffset: 16)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.f32ReinterpretI32)
        code.op(WasmOpcode.f64PromoteF32)
        code.elseBranch()
        code.localGet(typeLocal)
        code.i64Const(stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .f64)
        emitLoadAt(&code, baseLocal: argLocal, byteOffset: 16)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.elseBranch()
        code.localGet(argLocal)
        code.op(WasmOpcode.f64ConvertI64S)
        code.end()
        code.end()
        code.op(WasmOpcode.i64ReinterpretF64)
    }

    /// Kotlin `Double.compare`/`Float.compare` total order on f64 bit
    /// patterns held in locals — NaN is greater than every value and
    /// -0.0 sorts before +0.0. Returns -1/0/1 on the stack.
    private static func emitFpTotalOrderBits(
        _ code: inout WasmCode,
        xBits: Int,
        yBits: Int
    ) {
        code.localGet(xBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.localGet(xBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Ne)
        code.openIf(result: .i64)
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Ne)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.elseBranch()
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Ne)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.localGet(xBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Eq)
        code.openIf(result: .i64)
        code.localGet(xBits)
        code.i64Const(63)
        code.op(WasmOpcode.i64ShrU)
        code.localGet(yBits)
        code.i64Const(63)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(xBits)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.end()
        code.elseBranch()
        code.localGet(xBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.localGet(yBits)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Lt)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.end()
        code.end()
        code.end()
    }

    static func emitCompareValuesBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let aH = argumentCount, bH = argumentCount + 1
        let tA = argumentCount + 2, tB = argumentCount + 3
        let fn = argumentCount + 4
        let bx = argumentCount + 5, by = argumentCount + 6
        let fpA = argumentCount + 7, fpB = argumentCount + 8
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(-1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        for (arg, flag) in [(0, aH), (1, bH)] {
            code.i64Const(L.dataStart)
            code.localGet(arg)
            code.op(WasmOpcode.i64LeU)
            code.globalGet(ctx.heapGlobal)
            code.localGet(arg)
            code.op(WasmOpcode.i64GtU)
            code.op(WasmOpcode.i32And)
            code.i64ExtendFromComparison()
            code.localSet(flag)
        }
        code.localGet(aH)
        code.localGet(bH)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.i64Const(1)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        for (arg, flag, tag) in [(0, aH, tA), (1, bH, tB)] {
            code.localGet(flag)
            code.i64Truthy()
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: arg, byteOffset: L.typeIDOffset)
            code.elseBranch()
            code.i64Const(0)
            code.end()
            code.localSet(tag)
        }
        let doubleTID = stableNominalTypeID("kotlin.Double")
        let floatTID = stableNominalTypeID("kotlin.Float")
        for (tag, flag) in [(tA, fpA), (tB, fpB)] {
            code.localGet(tag)
            code.i64Const(doubleTID)
            code.op(WasmOpcode.i64Eq)
            code.localGet(tag)
            code.i64Const(floatTID)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.i64ExtendFromComparison()
            code.localSet(flag)
        }
        code.localGet(fpA)
        code.localGet(fpB)
        code.op(WasmOpcode.i64Or)
        code.i64Truthy()
        code.openIf()
        emitFpOperandBits(&code, argLocal: 0, typeLocal: tA)
        code.localSet(bx)
        emitFpOperandBits(&code, argLocal: 1, typeLocal: tB)
        code.localSet(by)
        emitFpTotalOrderBits(&code, xBits: bx, yBits: by)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(tA)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.localGet(tB)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_string_compareTo_member", 2)
        code.op(WasmOpcode.return)
        code.end()
        // Comparable dispatch on the lhs (interface `kotlin.Comparable`,
        // method slot 0, receiver-first ABI).
        code.localGet(aH)
        code.i64Truthy()
        code.openIf()
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.Comparable"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(fn)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.elseBranch()
        code.localGet(0)
        code.localGet(1)
        code.localGet(fn)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(2)))
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.i64Const(1)
        code.end()
    }

    static func emitInvokeComparatorBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let fn = argumentCount
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(1)
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.Comparator"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(fn)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(1)
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        code.localGet(2)
        code.localGet(fn)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(3)))
    }

    static func emitComparatorFactoryBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        descending: Bool,
        argumentCount: Int
    ) {
        let obj = argumentCount
        code.i64Const(3)
        code.i64Const(stableNominalTypeID(
            descending
                ? "kotlin.comparisons.ReverseOrderComparator"
                : "kotlin.comparisons.NaturalOrderComparator"
        ))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(obj)
        code.localGet(obj)
        code.i64Const(stableNominalTypeID("kotlin.Comparator"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
        code.op(WasmOpcode.drop)
        code.localGet(obj)
        code.i64Const(0)
        code.i64Const(0)
        code.i64Const(Int64(ctx.module.tableSlot(
            forFunction: ctx.emittedHelperIndex(
                for: descending
                    ? "__kk_wasm_comparator_desc"
                    : "__kk_wasm_comparator_natural",
                argumentCount: 3
            )
        )))
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
        code.op(WasmOpcode.drop)
        code.localGet(obj)
    }

    enum StableSortMode {
        case comparator, selector, comparison
    }

    static func emitStableSortBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        mode: StableSortMode,
        argumentCount: Int
    ) {
        let n = argumentCount, arr = argumentCount + 1
        let i = argumentCount + 2, j = argumentCount + 3
        let e = argumentCount + 4, c = argumentCount + 5
        let ka = argumentCount + 6, kb = argumentCount + 7
        func guardWrite(_ code: inout WasmCode) {
            // A user comparator/selector may freeze the root or invalidate
            // its view. Recheck after callbacks, not only on entry.
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
            emitEffectiveListReadOnly(&code)
            code.i64Truthy()
            code.openIf()
            emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Match the source implementation's size read before deciding if
        // this list needs a write. Empty and singleton lists are no-ops.
        emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localTee(n)
        code.i64Const(1)
        code.op(WasmOpcode.i64LeS)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(arr)
        code.i64Const(1)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(n)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(e)
        code.localGet(i)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.i64Const(0)
        code.op(WasmOpcode.i64LeS)
        code.brIf(1)
        switch mode {
        case .comparator, .comparison:
            code.localGet(1)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(j)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, mode == .comparator ? "__kk_wasm_invoke_comparator" : "kk_function_invoke_2", 3)
        case .selector:
            code.localGet(1)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(j)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            emitHelperCall(&code, ctx: ctx, "kk_function_invoke", 2)
            code.localSet(ka)
            code.localGet(1)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "kk_function_invoke", 2)
            code.localSet(kb)
            code.localGet(2)
            code.i64Truthy()
            code.openIf()
            code.localGet(ka)
            code.localSet(argumentCount + 8)
            code.localGet(kb)
            code.localSet(ka)
            code.localGet(argumentCount + 8)
            code.localSet(kb)
            code.end()
            code.localGet(ka)
            code.localGet(kb)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        }
        code.localSet(c)
        code.globalGet(ctx.thrownGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        // Both stores below are reached only after this comparison, with
        // no intervening user call. Check even when no shift is needed.
        guardWrite(&code)
        code.localGet(c)
        code.i64Const(0)
        code.op(WasmOpcode.i64LeS)
        code.brIf(1)
        code.localGet(arr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(arr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.localSet(j)
        code.br(0)
        code.end()
        code.end()
        code.localGet(arr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(e)
        code.i64Store(offset: 0)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    static func emitPrimArraySortBody(
        _ code: inout WasmCode,
        argumentCount: Int
    ) {
        let n = argumentCount, i = argumentCount + 1
        let j = argumentCount + 2, e = argumentCount + 3
        let c = argumentCount + 4
        emitLoadMetaBody(&code)
        code.localSet(n)
        code.i64Const(1)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(n)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(e)
        code.localGet(i)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.i64Const(0)
        code.op(WasmOpcode.i64LeS)
        code.brIf(1)
        // Shift while arr[j-1] > e (ascending) or arr[j-1] < e (descending).
        // Wasm frames cannot consume operands pushed before the `if`, so each
        // arm reloads arr[j-1] itself.
        code.localGet(1)
        code.i64Truthy()
        code.openIf(result: .i32)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(e)
        code.op(WasmOpcode.i64LtS)
        code.elseBranch()
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(e)
        code.op(WasmOpcode.i64GtS)
        code.end()
        code.op(WasmOpcode.i64ExtendI32U)
        code.localSet(c)
        code.localGet(c)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(j)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Add)
        code.localSet(j)
        code.br(0)
        code.end()
        code.end()
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(e)
        code.i64Store(offset: 0)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    /// RuntimeABI's primitive floating extrema select an original operand.
    /// Preserve the first NaN's payload and signed zero like Native.
    static func emitPrimitiveFloatingExtremumBody(
        _ code: inout WasmCode,
        isFloat: Bool,
        maximum: Bool
    ) {
        func operand(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            if isFloat {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
            } else {
                code.op(WasmOpcode.f64ReinterpretI64)
            }
        }
        operand(&code, 0)
        operand(&code, 0)
        code.op(isFloat ? WasmOpcode.f32Ne : WasmOpcode.f64Ne)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()

        // When both operands are zeros, prefer the rhs if its sign is
        // negative for min, or the lhs sign is negative for max.
        let magnitudeMask: Int64 = isFloat ? 0x7FFF_FFFF : Int64.max
        let signMask: Int64 = isFloat ? 0x8000_0000 : Int64.min
        code.localGet(0)
        code.i64Const(magnitudeMask)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(1)
        code.i64Const(magnitudeMask)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.localGet(maximum ? 0 : 1)
        code.i64Const(signMask)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(1)
        code.op(WasmOpcode.return)
        code.end()

        operand(&code, 0)
        operand(&code, 1)
        if isFloat {
            code.op(maximum ? WasmOpcode.f32Ge : WasmOpcode.f32Le)
        } else {
            code.op(maximum ? WasmOpcode.f64Ge : WasmOpcode.f64Le)
        }
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        code.localGet(1)
        code.end()
    }

    static func emitMinMaxOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        maximum: Bool,
        argumentCount: Int
    ) {
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        code.localSet(argumentCount)
        code.localGet(argumentCount)
        code.i64Const(0)
        code.op(maximum ? WasmOpcode.i64GeS : WasmOpcode.i64LeS)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        code.localGet(1)
        code.end()
    }

    static func emitIndexedValueNewBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let obj = argumentCount
        code.i64Const(5)
        code.i64Const(stableNominalTypeID("kotlin.collections.IndexedValue"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(obj)
        emitStoreAt(&code, baseLocal: obj, byteOffset: L.pairFirstOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: obj, byteOffset: L.pairSecondOffset, valueLocal: 1)
        code.localGet(obj)
    }
}
