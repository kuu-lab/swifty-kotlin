import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static let inlineCalleeNames: Set<String> = [
        "kk_int_narrow",
        "kk_uint_narrow",
        "kk_op_ishl", "kk_op_ishr", "kk_op_iushr",
        "kk_abort_unreachable",
        "kk_op_not",
        "kk_lateinit_is_initialized",
        "kk_lateinit_get_or_throw",
        "kk_op_inv",
    ]

    private static func boxUnboxClassification(for name: String) -> LeanWasmBoxUnboxClassification {
        requireLeanResult(classifyWasmBoxUnboxNameWithLean(name))
    }

    static func boxUnboxClassificationIfCandidate(
        for name: String
    ) -> LeanWasmBoxUnboxClassification? {
        guard name.hasPrefix("kk_box_") || name.hasPrefix("kk_unbox_") else { return nil }
        return boxUnboxClassification(for: name)
    }

    static func isInlineCallee(
        _ name: String,
        boxUnboxClassification: LeanWasmBoxUnboxClassification? = nil
    ) -> Bool {
        if inlineCalleeNames.contains(name)
            || arithmeticOpcodes[name] != nil
            || floatBinaryOpcodes[name] != nil
            || floatRemOps.contains(name)
            || isConversionCallee(name)
        {
            return true
        }
        let classification = boxUnboxClassification ?? self.boxUnboxClassificationIfCandidate(for: name)
        return classification?.family == .box || classification?.family == .unbox
    }

    static func emitInlineCallee(
        name: String,
        code: inout WasmCode,
        ctx: WasmModuleContext,
        emission: WasmFunctionEmission,
        boxUnboxClassification: LeanWasmBoxUnboxClassification? = nil
    ) {
        let classification = boxUnboxClassification ?? Self.boxUnboxClassificationIfCandidate(for: name)
        if classification?.family == .box {
            if let helper = classification?.helper {
                code.call(ctx.emittedHelperIndex(for: helper, argumentCount: 1))
            }
            return
        }
        if classification?.family == .unbox {
            if let helper = classification?.helper {
                code.call(ctx.emittedHelperIndex(for: helper, argumentCount: 1))
            }
            return
        }
        if floatBinaryOpcodes[name] != nil || floatRemOps.contains(name) {
            emitFloatArithmetic(name: name, code: &code, ctx: ctx, scratch: emission.scratchLocal)
            return
        }
        if let conversion = parseConversion(name), !isEmittedHelperName(name) {
            emitNumericConversion(conversion, code: &code)
            return
        }
        if let opcode = arithmeticOpcodes[name] {
            if checkedDivRemCallees.contains(name) {
                emitCheckedDivRem(opcode: opcode, code: &code, ctx: ctx, emission: emission)
            } else {
                code.op(opcode)
                if comparisonOpcodes.contains(name) {
                    code.i64ExtendFromComparison()
                }
            }
            return
        }
        switch name {
        case "kk_int_narrow":
            code.i64Const(32)
            code.op(WasmOpcode.i64Shl)
            code.i64Const(32)
            code.op(WasmOpcode.i64ShrS)
        case "kk_uint_narrow":
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32U)
        case "kk_op_ishl", "kk_op_ishr", "kk_op_iushr":
            // i32 operations mask the count to five bits; the resulting
            // Kotlin Int occupies a sign-extended runtime word.
            code.localSet(emission.scratchLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(emission.scratchLocal)
            code.op(WasmOpcode.i32WrapI64)
            let opcode = switch name {
            case "kk_op_ishl": WasmOpcode.i32Shl
            case "kk_op_ishr": WasmOpcode.i32ShrS
            default: WasmOpcode.i32ShrU
            }
            code.op(opcode)
            code.op(WasmOpcode.i64ExtendI32S)
        case "kk_abort_unreachable":
            code.op(WasmOpcode.unreachable)
            code.i64Const(0)
        case "kk_op_not":
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case "kk_lateinit_is_initialized":
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Ne)
            code.i64ExtendFromComparison()
        case "kk_lateinit_get_or_throw":
            // `(field, propertyName) -> T`: the sentinel means the property
            // was never assigned — report it through the thrown channel
            // without `return` (the inline emit shares the caller's frame).
            code.localSet(emission.scratchLocal + 1)
            code.localSet(emission.scratchLocal)
            code.localGet(emission.scratchLocal)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, "lateinit property ")
            code.localGet(emission.scratchLocal + 1)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, " has not been initialized")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_uninitialized_property_access_exception_new_message", 1)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.elseBranch()
            code.localGet(emission.scratchLocal)
            code.end()
        case "kk_op_inv":
            code.i64Const(-1)
            code.op(WasmOpcode.i64Xor)
        default:
            code.i64Const(0)
        }
    }

    private static let floatBinaryOpcodes: [String: UInt8] = [
        "kk_op_dadd": WasmOpcode.f64Add,
        "kk_op_dsub": WasmOpcode.f64Sub,
        "kk_op_dmul": WasmOpcode.f64Mul,
        "kk_op_ddiv": WasmOpcode.f64Div,
        "kk_op_deq": WasmOpcode.f64Eq,
        "kk_op_dne": WasmOpcode.f64Ne,
        "kk_op_dlt": WasmOpcode.f64Lt,
        "kk_op_dle": WasmOpcode.f64Le,
        "kk_op_dgt": WasmOpcode.f64Gt,
        "kk_op_dge": WasmOpcode.f64Ge,
        "kk_op_fadd": WasmOpcode.f32Add,
        "kk_op_fsub": WasmOpcode.f32Sub,
        "kk_op_fmul": WasmOpcode.f32Mul,
        "kk_op_fdiv": WasmOpcode.f32Div,
        "kk_op_feq": WasmOpcode.f32Eq,
        "kk_op_fne": WasmOpcode.f32Ne,
        "kk_op_flt": WasmOpcode.f32Lt,
        "kk_op_fle": WasmOpcode.f32Le,
        "kk_op_fgt": WasmOpcode.f32Gt,
        "kk_op_fge": WasmOpcode.f32Ge,
    ]

    private static let floatRemOps: Set<String> = [
        "kk_op_dmod", "kk_op_dfloor_mod", "kk_op_fmod", "kk_op_ffloor_mod",
    ]

    private static let integerWidths: [String: (bits: Int64, signed: Bool)] = [
        "byte": (8, true), "short": (16, true), "int": (32, true), "long": (64, true),
        "ubyte": (8, false), "ushort": (16, false), "char": (16, false),
        "uint": (32, false), "ulong": (64, false),
    ]

    private static func parseConversion(
        _ name: String
    ) -> (from: (bits: Int64, signed: Bool), to: String)? {
        guard name.hasPrefix("kk_") else { return nil }
        let parts = name.dropFirst(3).split(separator: "_")
        guard parts.count == 3, parts[1] == "to",
              let from = integerWidths[String(parts[0])] else { return nil }
        let dst = String(parts[2])
        guard dst == "double" || dst == "float" || integerWidths[dst] != nil else {
            return nil
        }
        return (from, dst)
    }

    static func isConversionCallee(_ name: String) -> Bool {
        !isEmittedHelperName(name) && parseConversion(name) != nil
    }

    /// Arg is the raw i64 already pushed by the call site. Integer narrowing
    /// re-normalizes the payload; fp destinations convert with the source's
    /// signedness (unsigned payloads are stored zero-extended, so the i64
    /// unsigned-convert opcodes see the correct magnitude).
    private static func emitNumericConversion(
        _ conversion: (from: (bits: Int64, signed: Bool), to: String),
        code: inout WasmCode
    ) {
        switch conversion.to {
        case "double":
            code.op(conversion.from.signed
                ? WasmOpcode.f64ConvertI64S : WasmOpcode.f64ConvertI64U)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "float":
            code.op(conversion.from.signed
                ? WasmOpcode.f32ConvertI64S : WasmOpcode.f32ConvertI64U)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        default:
            guard let dst = integerWidths[conversion.to], dst.bits != 64 else { return }
            if dst.signed {
                code.i64Const(64 - dst.bits)
                code.op(WasmOpcode.i64Shl)
                code.i64Const(64 - dst.bits)
                code.op(WasmOpcode.i64ShrS)
            } else {
                code.i64Const((Int64(1) << dst.bits) - 1)
                code.op(WasmOpcode.i64And)
            }
        }
    }

    private static func emitFloatArithmetic(
        name: String,
        code: inout WasmCode,
        ctx: WasmModuleContext,
        scratch: Int
    ) {
        let isFloat = name.hasPrefix("kk_op_f")
        if let op = floatBinaryOpcodes[name] {
            // Two i64 operands [a, b] with b on top: park b in scratch so each
            // operand can be reinterpreted in turn (reinterpret only touches
            // the stack top).
            code.localSet(scratch)
            if isFloat {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
                code.localGet(scratch)
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
            } else {
                code.op(WasmOpcode.f64ReinterpretI64)
                code.localGet(scratch)
                code.op(WasmOpcode.f64ReinterpretI64)
            }
            code.op(op)
            if op == WasmOpcode.f64Eq || op == WasmOpcode.f64Ne ||
               op == WasmOpcode.f64Lt || op == WasmOpcode.f64Le ||
               op == WasmOpcode.f64Gt || op == WasmOpcode.f64Ge ||
               op == WasmOpcode.f32Eq || op == WasmOpcode.f32Ne ||
               op == WasmOpcode.f32Lt || op == WasmOpcode.f32Le ||
               op == WasmOpcode.f32Gt || op == WasmOpcode.f32Ge
            {
                code.i64ExtendFromComparison()
            } else if isFloat {
                code.op(WasmOpcode.i32ReinterpretF32)
                code.op(WasmOpcode.i64ExtendI32U)
            } else {
                code.op(WasmOpcode.i64ReinterpretF64)
            }
            return
        }
        let floorMod = name == "kk_op_dfloor_mod" || name == "kk_op_ffloor_mod"
        let aL = scratch, bL = scratch + 1, rL = scratch + 2
        code.localSet(bL)
        code.localSet(aL)
        if !floorMod {
            // The exact binary reduction avoids a rounded or overflowing quotient.
            // Float inputs and their truncating remainder are exactly representable
            // in f64; demote only after the helper returns, preserving signed zero.
            for local in [aL, bL] {
                code.localGet(local)
                if isFloat {
                    code.op(WasmOpcode.i32WrapI64)
                    code.op(WasmOpcode.f32ReinterpretI32)
                    code.op(WasmOpcode.f64PromoteF32)
                    code.op(WasmOpcode.i64ReinterpretF64)
                }
            }
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_trunc_remainder", 2)
            if isFloat {
                code.op(WasmOpcode.f64ReinterpretI64)
                code.op(WasmOpcode.f32DemoteF64)
                code.op(WasmOpcode.i32ReinterpretF32)
                code.op(WasmOpcode.i64ExtendI32U)
            }
            return
        }
        code.localGet(aL)
        if isFloat { code.op(WasmOpcode.i32WrapI64); code.op(WasmOpcode.f32ReinterpretI32) }
        else { code.op(WasmOpcode.f64ReinterpretI64) }
        code.localGet(aL)
        if isFloat { code.op(WasmOpcode.i32WrapI64); code.op(WasmOpcode.f32ReinterpretI32) }
        else { code.op(WasmOpcode.f64ReinterpretI64) }
        code.localGet(bL)
        if isFloat { code.op(WasmOpcode.i32WrapI64); code.op(WasmOpcode.f32ReinterpretI32) }
        else { code.op(WasmOpcode.f64ReinterpretI64) }
        code.op(isFloat ? WasmOpcode.f32Div : WasmOpcode.f64Div)
        code.op(floorMod
            ? (isFloat ? WasmOpcode.f32Floor : WasmOpcode.f64Floor)
            : (isFloat ? WasmOpcode.f32Trunc : WasmOpcode.f64Trunc))
        code.localGet(bL)
        if isFloat { code.op(WasmOpcode.i32WrapI64); code.op(WasmOpcode.f32ReinterpretI32) }
        else { code.op(WasmOpcode.f64ReinterpretI64) }
        code.op(isFloat ? WasmOpcode.f32Mul : WasmOpcode.f64Mul)
        code.op(isFloat ? WasmOpcode.f32Sub : WasmOpcode.f64Sub)
        if floorMod {
            code.op(isFloat ? WasmOpcode.i32ReinterpretF32 : WasmOpcode.i64ReinterpretF64)
            if isFloat { code.op(WasmOpcode.i64ExtendI32U) }
            code.localSet(rL)
            code.localGet(rL)
            code.i64Const(0x7FFF_FFFF_FFFF_FFFF)
            code.op(WasmOpcode.i64And)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.i64Const(0)
            if isFloat {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
                code.localGet(bL)
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
                code.op(WasmOpcode.f32Copysign)
                code.op(WasmOpcode.i32ReinterpretF32)
                code.op(WasmOpcode.i64ExtendI32U)
            } else {
                code.op(WasmOpcode.f64ReinterpretI64)
                code.localGet(bL)
                code.op(WasmOpcode.f64ReinterpretI64)
                code.op(WasmOpcode.f64Copysign)
                code.op(WasmOpcode.i64ReinterpretF64)
            }
            code.elseBranch()
            code.localGet(rL)
            code.end()
        } else {
            code.op(isFloat ? WasmOpcode.i32ReinterpretF32 : WasmOpcode.i64ReinterpretF64)
            if isFloat { code.op(WasmOpcode.i64ExtendI32U) }
        }
    }

    private static let arithmeticOpcodes: [String: UInt8] = [
        "kk_op_add": WasmOpcode.i64Add,
        "kk_op_sub": WasmOpcode.i64Sub,
        "kk_op_mul": WasmOpcode.i64Mul,
        "kk_op_div": WasmOpcode.i64DivS,
        "kk_op_rem": WasmOpcode.i64RemS,
        "kk_op_mod": WasmOpcode.i64RemS,
        "kk_op_udiv": WasmOpcode.i64DivU,
        "kk_op_urem": WasmOpcode.i64RemU,
        "kk_op_eq": WasmOpcode.i64Eq,
        "kk_op_ne": WasmOpcode.i64Ne,
        "kk_op_lt": WasmOpcode.i64LtS,
        "kk_op_le": WasmOpcode.i64LeS,
        "kk_op_gt": WasmOpcode.i64GtS,
        "kk_op_ge": WasmOpcode.i64GeS,
        "kk_op_ult": WasmOpcode.i64LtU,
        "kk_op_ule": WasmOpcode.i64LeU,
        "kk_op_ugt": WasmOpcode.i64GtU,
        "kk_op_uge": WasmOpcode.i64GeU,
        "kk_op_and": WasmOpcode.i64And,
        "kk_op_or": WasmOpcode.i64Or,
        "kk_op_xor": WasmOpcode.i64Xor,
        "kk_op_band": WasmOpcode.i64And,
        "kk_op_bor": WasmOpcode.i64Or,
        "kk_op_bxor": WasmOpcode.i64Xor,
        "kk_op_shl": WasmOpcode.i64Shl,
        "kk_op_shr": WasmOpcode.i64ShrS,
        "kk_op_ushr": WasmOpcode.i64ShrU,
        "kk_op_lshl": WasmOpcode.i64Shl,
        "kk_op_lshr": WasmOpcode.i64ShrS,
        "kk_op_lushr": WasmOpcode.i64ShrU,
    ]

    private static let comparisonOpcodes: Set<String> = [
        "kk_op_eq", "kk_op_ne", "kk_op_lt", "kk_op_le", "kk_op_gt", "kk_op_ge",
        "kk_op_ult", "kk_op_ule", "kk_op_ugt", "kk_op_uge",
    ]

    private static let checkedDivRemCallees: Set<String> = [
        "kk_op_div", "kk_op_rem", "kk_op_mod", "kk_op_udiv", "kk_op_urem",
    ]

    /// Kotlin throws ArithmeticException on /0 rather than trapping; signal it
    /// through the thrown channel instead of a WebAssembly arithmetic trap.
    private static func emitCheckedDivRem(
        opcode: UInt8,
        code: inout WasmCode,
        ctx: WasmModuleContext,
        emission: WasmFunctionEmission
    ) {
        let lhs = emission.scratchLocal
        let rhs = emission.scratchLocal + 1
        code.localSet(rhs)
        code.localSet(lhs)
        code.localGet(rhs)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        if opcode == WasmOpcode.i64DivU || opcode == WasmOpcode.i64RemU {
            emitLiteralString(&code, ctx: ctx, "/ by zero")
            emitHelperCall(&code, ctx: ctx, "__kk_arithmetic_exception_new_message", 1)
        } else {
            code.i64Const(1)
        }
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(lhs)
        code.localGet(rhs)
        code.op(opcode)
        code.end()
    }
}
