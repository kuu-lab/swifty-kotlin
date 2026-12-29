import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static func emitParseFail(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        orNull: Bool
    ) {
        if orNull {
            code.i64Const(L.nullSentinel)
        } else {
            emitLiteralString(&code, ctx: ctx, "For input string")
            emitThrow(&code, ctx: ctx,
                      ctorName: "__kk_number_format_exception_new_message")
        }
        code.op(WasmOpcode.return)
    }

    static func emitStringParseIntBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        wide: Bool,
        orNull: Bool,
        argumentCount: Int
    ) {
        let i = argumentCount, len = argumentCount + 1
        let data = argumentCount + 2, acc = argumentCount + 3
        let neg = argumentCount + 4, d = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(len)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)
        code.i64Const(0)
        code.localSet(i)
        code.i64Const(0)
        code.localSet(neg)
        code.localGet(len)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load8U()
        code.i64ExtendFromComparison()
        code.localSet(d)
        code.localGet(d)
        code.i64Const(0x2B)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(1)
        code.localSet(i)
        code.end()
        code.localGet(d)
        code.i64Const(0x2D)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(1)
        code.localSet(i)
        code.i64Const(1)
        code.localSet(neg)
        code.end()
        code.localGet(i)
        code.localGet(len)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        code.i64Const(0)
        code.localSet(acc)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(len)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.i64ExtendFromComparison()
        code.localTee(d)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.localGet(d)
        code.i64Const(0x30)
        code.op(WasmOpcode.i64Sub)
        code.elseBranch()
        // Kotlin's decimal parser visits UTF-16 Char values. Decode one
        // non-ASCII WTF-8 scalar, reject malformed bytes and supplementary
        // scalars, then reuse the existing Char digit (not numeric-value) map.
        code.localGet(data)
        code.localGet(len)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.localTee(d)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        code.localGet(d)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        // The loop tail still advances by one byte. For a valid multibyte
        // digit, skip the remaining bytes here.
        code.localGet(i)
        code.localGet(d)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.localGet(d)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        emitHelperCall(&code, ctx: ctx, "__kk_char_digit_value", 1)
        code.end()
        code.localTee(d)
        code.i64Const(9)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        if wide {
            // Accumulate in the negative range, where Long.MIN_VALUE is
            // representable. Check both operations before overflow.
            code.localGet(acc)
            code.i64Const(Int64.min / 10)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
            code.localGet(acc)
            code.i64Const(10)
            code.op(WasmOpcode.i64Mul)
            code.localSet(acc)
            code.localGet(acc)
            code.localGet(neg)
            code.i64Truthy()
            code.openIf(result: .i64)
            code.i64Const(Int64.min)
            code.elseBranch()
            code.i64Const(-Int64.max)
            code.end()
            code.localGet(d)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
            code.localGet(acc)
            code.localGet(d)
            code.op(WasmOpcode.i64Sub)
            code.localSet(acc)
        } else {
            code.localGet(acc)
            code.i64Const(Int64.max / 10 - 1)
            code.op(WasmOpcode.i64GtU)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
            code.localGet(acc)
            code.i64Const(10)
            code.op(WasmOpcode.i64Mul)
            code.localGet(d)
            code.op(WasmOpcode.i64Add)
            code.localSet(acc)
            code.localGet(acc)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
        }
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(neg)
        code.i64Truthy()
        code.openIf(result: .i64)
        if wide {
            code.localGet(acc)
        } else {
            code.i64Const(0)
            code.localGet(acc)
            code.op(WasmOpcode.i64Sub)
        }
        code.elseBranch()
        if wide {
            code.i64Const(0)
            code.localGet(acc)
            code.op(WasmOpcode.i64Sub)
        } else {
            code.localGet(acc)
        }
        code.end()
        code.localSet(acc)
        if !wide {
            code.localGet(acc)
            code.i64Const(Int64(Int32.max) + 1)
            code.op(WasmOpcode.i64GeS)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
            code.localGet(acc)
            code.i64Const(Int64(Int32.min) - 1)
            code.op(WasmOpcode.i64LeS)
            code.openIf()
            emitParseFail(&code, ctx: ctx, orNull: orNull)
            code.end()
        }
        code.localGet(acc)
        if wide && orNull {
            // A valid Long.MIN_VALUE has the same bits as the failure
            // sentinel. The existing non-null helper boxes only that value.
            // Parse failures return before this successful result boundary.
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_long_sentinel", 1)
        }
    }

    static func emitStringToBooleanBody(
        _ code: inout WasmCode,
        argumentCount: Int
    ) {
        let i = argumentCount, data = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.i64Const(4)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.i64Const(4)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.op(WasmOpcode.i64ExtendI32U)
        code.i64Const(0x20)
        code.op(WasmOpcode.i64Or)
        code.localGet(i)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(0x74)
        code.elseBranch()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0x72)
        code.elseBranch()
        code.localGet(i)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0x75)
        code.elseBranch()
        code.i64Const(0x65)
        code.end()
        code.end()
        code.end()
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(1)
    }

    static func emitStringParseFpBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        wide: Bool,
        orNull: Bool,
        argumentCount: Int
    ) {
        let len = argumentCount, data = argumentCount + 1
        let scratch = argumentCount + 2, bits = argumentCount + 3
        let heapBefore = argumentCount + 4, scratchSize = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(len)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)

        // wasm_decimal_parse.c lays scratch out as the length-byte digit copy,
        // 8-byte alignment padding, nine (length + 1024)-limb u32 big integers,
        // and 64 bytes of slack. The generated parser performs no allocations,
        // so its allocation is always the heap top. Zero it before rewinding:
        // later object allocations rely on fresh linear memory being zeroed.
        code.globalGet(ctx.heapGlobal)
        code.localSet(heapBefore)
        code.localGet(len)
        code.i64Const(7)
        code.op(WasmOpcode.i64Add)
        code.i64Const(-8)
        code.op(WasmOpcode.i64And)
        code.localGet(len)
        code.i64Const(36)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.i64Const(36 * 1024 + 64)
        code.op(WasmOpcode.i64Add)
        code.localTee(scratchSize)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(scratch)

        code.localGet(data)
        code.localGet(len)
        code.localGet(scratch)
        code.i64Const(wide ? 0 : 1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_decimal_parse_exact", 4)
        code.localSet(bits)
        code.localGet(scratch)
        code.i64Const(16)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(0)
        code.localGet(scratchSize)
        code.i64Const(16 + 7)
        code.op(WasmOpcode.i64Add)
        code.i64Const(-8)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryFillSubopcode)
        code.u(0)
        code.localGet(heapBefore)
        code.globalSet(ctx.heapGlobal)
        code.localGet(bits)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        // The exact decimal converter intentionally accepts only decimal
        // syntax. Recognize the three unpadded infinity spellings here,
        // after its scratch has been released. A length guard precedes
        // every byte read; no new allocation or parser ABI is needed.
        for (spelling, negative) in [("Infinity", false), ("+Infinity", false), ("-Infinity", true)] {
            code.openBlock()
            code.localGet(len)
            code.i64Const(Int64(spelling.utf8.count))
            code.op(WasmOpcode.i64Ne)
            code.brIf(0)
            for (index, byte) in spelling.utf8.enumerated() {
                code.localGet(data)
                code.op(WasmOpcode.i32WrapI64)
                code.i32Const(Int32(index))
                code.op(WasmOpcode.i32Add)
                code.i32Load8U()
                code.i32Const(Int32(byte))
                code.op(WasmOpcode.i32Eq)
                code.op(WasmOpcode.i32Eqz)
                code.brIf(0)
            }
            let doubleBits: UInt64 = negative ? 0xFFF0_0000_0000_0000 : 0x7FF0_0000_0000_0000
            let floatBits: Int64 = negative ? 0xFF80_0000 : 0x7F80_0000
            code.i64Const(wide ? Int64(bitPattern: doubleBits) : floatBits)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitParseFail(&code, ctx: ctx, orNull: orNull)
        code.end()
        if wide && orNull {
            // Successful -0.0 has the raw nullable sentinel bits. The
            // scratch has already been released; preserve the value in
            // the existing non-null Double box rather than returning null.
            code.localGet(bits)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(bits)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_double", 1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(bits)
    }

    static func emitStringSliceAtMatchBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let idx = argumentCount, dlen = argumentCount + 1
        let start = argumentCount + 2, end = argumentCount + 3
        let slen = argumentCount + 4
        let last = name.contains("_last")
        let after = name.contains("after")
        let charDelim = name.hasSuffix("_char")
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        code.call(ctx.emittedHelperIndex(
            for: last
                ? (charDelim ? "__kk_wasm_string_last_index_of_char_nostart" : "__kk_wasm_string_last_index_of_nostart")
                : (charDelim ? "__kk_wasm_string_index_of_char" : "__kk_wasm_string_index_of"),
            argumentCount: 3
        ))
        code.localSet(idx)
        code.localGet(idx)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        if argumentCount > 2 {
            code.localGet(2)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.localGet(0)
            code.elseBranch()
            code.localGet(2)
            code.end()
        } else {
            code.localGet(0)
        }
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(-1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localSet(slen)
        if charDelim {
            code.i64Const(1)
        } else {
            code.localGet(1)
            code.i64Const(-1)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        }
        code.localSet(dlen)
        if after {
            code.localGet(idx)
            code.localGet(dlen)
            code.op(WasmOpcode.i64Add)
            code.localSet(start)
            code.localGet(slen)
            code.localSet(end)
        } else {
            code.i64Const(0)
            code.localSet(start)
            code.localGet(idx)
            code.localSet(end)
        }
        code.localGet(0)
        code.localGet(start)
        code.localGet(end)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring_to", 3)
    }

    static func emitStringRemoveAffixBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        prefix: Bool,
        argumentCount: Int
    ) {
        let alen = argumentCount, slen = argumentCount + 1
        let ok = argumentCount + 2
        for (input, output) in [(1, alen), (0, slen)] {
            code.localGet(input)
            code.i64Const(-1)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
            code.localSet(output)
        }
        code.localGet(0)
        code.localGet(1)
        code.call(ctx.emittedHelperIndex(
            for: prefix
                ? "__kk_wasm_string_starts_with"
                : "__kk_wasm_string_ends_with",
            argumentCount: 2
        ))
        code.localSet(ok)
        code.localGet(ok)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.localGet(0)
        if prefix {
            code.localGet(alen)
            code.localGet(slen)
        } else {
            code.i64Const(0)
            code.localGet(slen)
            code.localGet(alen)
            code.op(WasmOpcode.i64Sub)
        }
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring_to", 3)
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

    static func emitStringPadBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        start: Bool,
        argumentCount: Int
    ) {
        let pad = argumentCount, plen = argumentCount + 1
        let need = argumentCount + 2, sBytes = argumentCount + 3
        let i = argumentCount + 4, buf = argumentCount + 5
        let j = argumentCount + 6, padB = argumentCount + 7
        let sB = argumentCount + 8, sD = argumentCount + 9
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Desired length ")
        code.localGet(1)
        code.i64Const(14) // Int
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, " is less than zero.")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        // The logical UTF-16 count can differ from the legacy header's
        // length word (for example, after slicing a non-ASCII String).
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
        code.localTee(need)
        code.localGet(1)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.localGet(need)
        code.op(WasmOpcode.i64Sub)
        code.localSet(need)
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
        code.localSet(pad)
        emitLoadAt(&code, baseLocal: pad, byteOffset: 16)
        code.localSet(plen)
        emitLoadAt(&code, baseLocal: pad, byteOffset: 0)
        code.localSet(padB)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(sD)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(sBytes)
        code.localGet(plen)
        code.localGet(need)
        code.op(WasmOpcode.i64Mul)
        code.localGet(sBytes)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localSet(i)
        func emitSCopy() {
            code.i64Const(0)
            code.localSet(j)
            code.openBlock()
            code.openLoop()
            code.localGet(j)
            code.localGet(sB)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            code.localGet(buf)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(i)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i32Add)
            code.localGet(sD)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(j)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i32Add)
            code.i32Load8U()
            code.i32Store8()
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
            code.localGet(j)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(j)
            code.br(0)
            code.end()
            code.end()
        }
        if !start {
            code.localGet(sBytes)
            code.localSet(sB)
            emitSCopy()
        }
        code.openBlock()
        code.openLoop()
        code.localGet(need)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.i64Const(0)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.localGet(plen)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(buf)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.localGet(padB)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(j)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.i32Store8()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.localGet(j)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(j)
        code.br(0)
        code.end()
        code.end()
        code.localGet(need)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(need)
        code.br(0)
        code.end()
        code.end()
        if start {
            code.localGet(sBytes)
            code.localSet(sB)
            emitSCopy()
        }
        // Repeated copies of a single Char cannot create a new surrogate
        // pair internally. Only the source/padding seam needs normalization.
        code.localGet(i)
        code.localGet(sBytes)
        code.op(WasmOpcode.i64Sub)
        code.localSet(need)
        emitCanonicalizeConcatBoundary(
            &code, ctx: ctx, buffer: buf,
            leftBytes: start ? need : sBytes, rightBytes: start ? sBytes : need,
            total: i, cursor: j, high: padB, low: sB, scalar: sD
        )
        code.localGet(buf)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
    }

    static func emitStringLinesBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let dst = argumentCount, i = argumentCount + 1
        let start = argumentCount + 2, len = argumentCount + 3
        let data = argumentCount + 4, e = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(len)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_array_list_of", 2)
        code.localSet(dst)
        code.i64Const(0)
        code.localSet(i)
        code.i64Const(0)
        code.localSet(start)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(len)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.i64ExtendFromComparison()
        code.localSet(e)
        code.equalsAny(e, [0x0A, 0x0D])
        code.openIf()
        code.localGet(dst)
        code.localGet(0)
        code.localGet(start)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
        code.op(WasmOpcode.drop)
        code.localGet(e)
        code.i64Const(0x0D)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localGet(len)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.op(WasmOpcode.i64ExtendI32U)
        code.i64Const(0x0A)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.end()
        code.end()
        code.end()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.localGet(i)
        code.localSet(start)
        code.elseBranch()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.end()
        code.br(0)
        code.end()
        code.end()
        code.localGet(dst)
        code.localGet(0)
        code.localGet(start)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
        code.op(WasmOpcode.drop)
        code.localGet(dst)
    }

    static func emitJoinToStringFullBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let it = argumentCount, res = argumentCount + 1
        let i = argumentCount + 2, e = argumentCount + 3
        let sepObj = argumentCount + 4, postObj = argumentCount + 5
        let truncObj = argumentCount + 6, tf = argumentCount + 7
        let mask = argumentCount + 8, limitL = argumentCount + 9
        // Iterator methods, transforms and object rendering can execute user
        // code. Stop at the first exception before consuming another element
        // or overwriting the original thrown-channel value.
        func returnIfThrown() {
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        // `$default` forwarders append an Int mask (bit i → param i
        // defaulted); direct calls supply every argument, so treat the mask
        // as 0 when arity has no mask slot.
        if argumentCount >= 8 {
            code.localGet(7)
        } else {
            code.i64Const(0)
        }
        code.localSet(mask)
        for (arg, bit, fallback, dstL) in [
            (1, 0, ", ", sepObj), (3, 2, "", postObj), (5, 4, "...", truncObj),
            (2, 1, "", res),
        ] {
            code.localGet(mask)
            code.i64Const(Int64(1 << bit))
            code.op(WasmOpcode.i64And)
            code.i64Truthy()
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, fallback)
            code.elseBranch()
            code.localGet(arg)
            code.end()
            code.localSet(dstL)
        }
        code.localGet(mask)
        code.i64Const(8)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.localGet(4)
        code.end()
        code.localSet(limitL)
        code.localGet(mask)
        code.i64Const(32)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        code.localGet(6)
        code.end()
        code.localSet(tf)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        code.localSet(it)
        returnIfThrown()
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        returnIfThrown()
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        // Kotlin pulls one additional element to discover truncation. Its
        // iterator side effects (and exceptions) precede the limit check,
        // but the transform must not run for that discarded element.
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        code.localSet(e)
        returnIfThrown()
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(res)
        code.localGet(sepObj)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.end()
        code.localGet(limitL)
        code.i64Const(0)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(i)
        code.localGet(limitL)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(res)
        code.localGet(truncObj)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.br(3)
        code.end()
        code.end()
        code.localGet(res)
        code.localGet(tf)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.localGet(tf)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.localGet(tf)
        code.localGet(e)
        emitHelperCall(&code, ctx: ctx, "kk_function_invoke", 2)
        returnIfThrown()
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        code.elseBranch()
        code.localGet(e)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        code.end()
        returnIfThrown()
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(res)
        code.localGet(postObj)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitErrorTodoBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        todo: Bool,
        argumentCount: Int
    ) {
        if todo {
            if argumentCount > 0 {
                emitLiteralString(&code, ctx: ctx,
                                  "An operation is not implemented: ")
                code.localGet(0)
                emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            } else {
                code.i64Const(0)
            }
            emitThrow(&code, ctx: ctx,
                      ctorName: "__kk_not_implemented_error_new_message")
        } else {
            code.localGet(0)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, "error")
            code.elseBranch()
            code.localGet(0)
            code.end()
            emitThrow(&code, ctx: ctx,
                      ctorName: "__kk_illegal_state_exception_new_message")
        }
    }


    /// Nominal type IDs are the frontend's stable hash: FNV-1a over the fqName
    /// masked to 55 bits (mirrors `runtimeStableNominalTypeID`).
    static func stableNominalTypeID(_ fqName: String) -> Int64 {
        let hash = StableFNV1a64.digest(fqName)
        let payload = Int64(bitPattern: hash) & ((Int64(1) << 55) - 1)
        return payload == 0 ? 1 : payload
    }
}
