import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static func emitLoadStringBytes(_ code: inout WasmCode, string: Int, data: Int, length: Int) {
        emitLoadAt(&code, baseLocal: string, byteOffset: 0)
        code.localSet(data)
        emitLoadAt(&code, baseLocal: string, byteOffset: 16)
        code.localSet(length)
    }

    private static func emitLoadByteSearchNeedle(
        _ code: inout WasmCode, ctx: WasmModuleContext, charNeedle: Bool, data: Int, length: Int
    ) {
        if charNeedle {
            code.i64Const(4)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(data)
            emitCharToUtf8(&code, charLocal: 1, bufLocal: data, lenLocal: length)
        } else {
            emitLoadStringBytes(&code, string: 1, data: data, length: length)
        }
    }

    private static func emitByteAt(_ code: inout WasmCode, dataLocal: Int, indexLocal: Int) {
        code.localGet(dataLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(indexLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.op(WasmOpcode.i64ExtendI32U)
    }

    private static func emitByteStore(_ code: inout WasmCode, bufLocal: Int, indexLocal: Int, valueLocal: Int) {
        code.localGet(bufLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(indexLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.localGet(valueLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
    }

    private static func emitAsciiCase(_ code: inout WasmCode, local: Int, upper: Bool = false) {
        code.localGet(local)
        code.i64Const(upper ? 97 : 65)
        code.op(WasmOpcode.i64GeU)
        code.localGet(local)
        code.i64Const(upper ? 122 : 90)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(local)
        code.i64Const(32)
        code.op(upper ? WasmOpcode.i64Sub : WasmOpcode.i64Add)
        code.localSet(local)
        code.end()
    }

    private static func emitCharUTF16Width(_ code: inout WasmCode, local: Int) {
        code.localGet(local)
        code.i64Const(0x1_0000)
        code.op(WasmOpcode.i64GeU)
        code.openIf(result: .i64)
        code.i64Const(2)
        code.elseBranch()
        code.i64Const(1)
        code.end()
    }

    /// Wraps `dataLocal`/`charLenLocal`/`byteLenLocal` into a boxed String
    /// object (`{typeID@-16, +0:data, +8:len, +16:byteLen}`), pushing it.
    static func emitWrapString(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        dataLocal: Int,
        charLenLocal: Int,
        byteLenLocal: Int,
        scratchLocal: Int
    ) {
        code.i64Const(32)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(scratchLocal)
        emitStoreStringLayout(
            &code, dataLocal: dataLocal, charLenLocal: charLenLocal, byteLenLocal: byteLenLocal, scratchLocal: scratchLocal
        )
    }

    private static func emitStoreStringLayout(
        _ code: inout WasmCode, dataLocal: Int, charLenLocal: Int, byteLenLocal: Int, scratchLocal: Int
    ) {
        emitStoreAtConst(&code, baseLocal: scratchLocal, byteOffset: L.typeIDOffset, value: L.stringTypeID)
        emitStoreAtConst(&code, baseLocal: scratchLocal, byteOffset: L.stringUTF16CacheOffset, value: 0)
        emitStoreAt(&code, baseLocal: scratchLocal, byteOffset: 0, valueLocal: dataLocal)
        emitStoreAt(&code, baseLocal: scratchLocal, byteOffset: 8, valueLocal: charLenLocal)
        emitStoreAt(&code, baseLocal: scratchLocal, byteOffset: 16, valueLocal: byteLenLocal)
        code.localGet(scratchLocal)
    }

    private static func emitCharUTF8Width(_ code: inout WasmCode, charLocal: Int) {
        code.localGet(charLocal)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        code.localGet(charLocal)
        code.i64Const(0x800)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        code.i64Const(2)
        code.elseBranch()
        code.i64Const(3)
        code.end()
        code.end()
    }

    static func emitCharToUtf8(_ code: inout WasmCode, charLocal: Int, bufLocal: Int, lenLocal: Int) {
        emitCharUTF8Width(&code, charLocal: charLocal)
        code.localSet(lenLocal)
        code.localGet(bufLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(lenLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(charLocal)
        code.elseBranch()
        code.localGet(lenLocal)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0xC0)
        code.localGet(charLocal)
        code.i64Const(6)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Or)
        code.elseBranch()
        code.i64Const(0xE0)
        code.localGet(charLocal)
        code.i64Const(12)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Or)
        code.end()
        code.end()
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.localGet(lenLocal)
        code.i64Const(2)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(bufLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(1)
        code.op(WasmOpcode.i32Add)
        code.localGet(lenLocal)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(charLocal)
        code.elseBranch()
        code.localGet(charLocal)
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
        code.localGet(lenLocal)
        code.i64Const(3)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(bufLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(2)
        code.op(WasmOpcode.i32Add)
        code.localGet(charLocal)
        code.i64Const(0x3F)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.end()
    }

    static func emitStringCaseBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int, upper: Bool
    ) {
        let data = argumentCount, len = argumentCount + 1, buf = argumentCount + 2
        let i = argumentCount + 3, c = argumentCount + 4, cl = argumentCount + 5
        emitLoadStringBytes(&code, string: 0, data: data, length: len)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 8)
        code.localSet(cl)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localSet(i)
        code.beginCountedLoop(index: i, limit: len, unsigned: true)
        emitByteAt(&code, dataLocal: data, indexLocal: i)
        code.localSet(c)
        emitAsciiCase(&code, local: c, upper: upper)
        emitByteStore(&code, bufLocal: buf, indexLocal: i, valueLocal: c)
        code.endCountedLoop(index: i)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: cl, byteLenLocal: len, scratchLocal: data)
    }

    /// Internal WTF-8 scalar read. The record stores the byte width in its
    /// high word and a Unicode scalar or an isolated surrogate in its low word.
    /// Zero denotes an invalid/end position; a literal NUL still has width one.
    static func emitStringReadWTF8ScalarBody(_ code: inout WasmCode) {
        // Params: data, byte count, byte offset. Locals: lead, width, scalar,
        // minimum scalar value, next offset, continuation byte.
        let lead = 3, width = 4, scalar = 5, minimum = 6, next = 7, continuation = 8
        func select(_ code: inout WasmCode, bytes: Int64, mask: Int64, minimumValue: Int64) {
            code.i64Const(bytes)
            code.localSet(width)
            code.localGet(lead)
            code.i64Const(mask)
            code.op(WasmOpcode.i64And)
            code.localSet(scalar)
            code.i64Const(minimumValue)
            code.localSet(minimum)
        }
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64GeU)
        code.returnIf(0)
        emitByteAt(&code, dataLocal: 0, indexLocal: 2)
        code.localSet(lead)
        code.localGet(lead)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.localGet(lead)
        code.i64Const(1 << 32)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(lead)
        code.i64Const(0xC2)
        code.op(WasmOpcode.i64LtU)
        code.localGet(lead)
        code.i64Const(0xF4)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.returnIf(0)
        code.localGet(lead)
        code.i64Const(0xE0)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        select(&code, bytes: 2, mask: 0x1F, minimumValue: 0x80)
        code.elseBranch()
        code.localGet(lead)
        code.i64Const(0xF0)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        select(&code, bytes: 3, mask: 0xF, minimumValue: 0x800)
        code.elseBranch()
        select(&code, bytes: 4, mask: 7, minimumValue: 0x10000)
        code.end()
        code.end()

        code.localGet(width)
        code.localGet(1)
        code.localGet(2)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.returnIf(0)
        code.localGet(2)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(next)
        code.openBlock()
        code.openLoop()
        code.localGet(next)
        code.localGet(2)
        code.op(WasmOpcode.i64Sub)
        code.localGet(width)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        emitByteAt(&code, dataLocal: 0, indexLocal: next)
        code.localSet(continuation)
        code.localGet(continuation)
        code.i64Const(0xC0)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        code.localGet(scalar)
        code.i64Const(6)
        code.op(WasmOpcode.i64Shl)
        code.localGet(continuation)
        code.i64Const(0x3F)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Or)
        code.localSet(scalar)
        code.endCountedLoop(index: next)
        code.localGet(scalar)
        code.localGet(minimum)
        code.op(WasmOpcode.i64LtU)
        code.localGet(scalar)
        code.i64Const(0x10FFFF)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.returnIf(0)
        code.localGet(width)
        code.i64Const(32)
        code.op(WasmOpcode.i64Shl)
        code.localGet(scalar)
        code.op(WasmOpcode.i64Or)
    }

    /// For target >= 0, returns (byte offset << 1) | insideSupplementaryPair.
    /// A negative target asks for the UTF-16 count instead. Returns -1 on
    /// an out-of-range cursor or malformed internal text.
    static func emitStringUTF16CursorBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let data = 2, bytes = 3, offset = 4, units = 5, record = 6
        let lastString = ctx.module.addGlobal(initialValue: 0, name: "$utf16_last_string")
        let lastUnits = ctx.module.addGlobal(initialValue: 0, name: "$utf16_last_units")
        let lastOffset = ctx.module.addGlobal(initialValue: 0, name: "$utf16_last_offset")
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.stringUTF16CacheOffset)
        code.localSet(record)

        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(record)
        code.i64Truthy()
        code.openIf()
        code.localGet(record)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.localGet(record)
        code.op(WasmOpcode.i64Sub)
        code.elseBranch()
        code.localGet(record)
        code.end()
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.return)
        code.end()
        code.elseBranch()
        code.localGet(record)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(1)
        code.localGet(record)
        code.op(WasmOpcode.i64GeU)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        code.localGet(1)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        // Resume earlier work only at an exact scalar boundary on the same
        // immutable String and only for a forwards request. Length scans do
        // not update this cursor; neither do half-pair results.
        code.localGet(0)
        code.globalGet(lastString)
        code.op(WasmOpcode.i64Eq)
        code.localGet(1)
        code.globalGet(lastUnits)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.globalGet(lastUnits)
        code.localSet(units)
        code.globalGet(lastOffset)
        code.localSet(offset)
        code.end()
        code.end()
        emitLoadStringBytes(&code, string: 0, data: data, length: bytes)
        code.openBlock()
        code.openLoop()
        code.localGet(units)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.globalSet(lastString)
        code.localGet(units)
        code.globalSet(lastUnits)
        code.localGet(offset)
        code.globalSet(lastOffset)
        code.localGet(offset)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(offset)
        code.localGet(bytes)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        code.localGet(data)
        code.localGet(bytes)
        code.localGet(offset)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.localTee(record)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(-1)
        code.op(WasmOpcode.return)
        code.end()
        code.increment(units)
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(units)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(offset)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(1)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.return)
        code.end()
        code.increment(units)
        code.end()
        code.localGet(offset)
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Add)
        code.localSet(offset)
        code.br(0)
        code.end()
        code.end()
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf(result: .i64)
        // For validated WTF-8, byte count equals code-unit count iff all
        // bytes are ASCII: each multibyte scalar strictly widens the bytes.
        code.localGet(units)
        code.localGet(bytes)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(units)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.i64Const(-1)
        code.localGet(units)
        code.op(WasmOpcode.i64Sub)
        code.end()
        code.localSet(record)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.stringUTF16CacheOffset, valueLocal: record)
        code.localGet(units)
        code.elseBranch()
        code.i64Const(-1)
        code.end()
    }

    private static func emitUTF16ReadScalar(
        _ code: inout WasmCode, ctx: WasmModuleContext, string: Int, cursor: Int
    ) {
        emitLoadAt(&code, baseLocal: string, byteOffset: 0)
        emitLoadAt(&code, baseLocal: string, byteOffset: 16)
        code.localGet(cursor)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrU)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
    }

    static func emitUTF16Surrogate(
        _ code: inout WasmCode, record: Int, low: Bool
    ) {
        code.localGet(record)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x1_0000)
        code.op(WasmOpcode.i64Sub)
        if low {
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64And)
        } else {
            code.i64Const(10)
            code.op(WasmOpcode.i64ShrU)
        }
        code.i64Const(low ? 0xDC00 : 0xD800)
        code.op(WasmOpcode.i64Add)
    }

    /// Leaves the existing UTF-16 cursor length query result on the stack.
    private static func emitStringLogicalLength(_ code: inout WasmCode, ctx: WasmModuleContext, stringLocal: Int) {
        code.localGet(stringLocal)
        code.i64Const(-1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
    }

    static func emitStringUTF16GetBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let cursor = argumentCount, record = cursor + 1
        code.openBlock()
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.brIf(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.stringUTF16CacheOffset)
        code.localTee(record)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
        code.op(WasmOpcode.drop)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.stringUTF16CacheOffset)
        code.localSet(record)
        code.end()
        code.localGet(record)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(1)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localGet(record)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(cursor)
        emitByteAt(&code, dataLocal: cursor, indexLocal: 1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localTee(cursor)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.brIf(0)
        emitUTF16ReadScalar(&code, ctx: ctx, string: 0, cursor: cursor)
        code.localTee(record)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(0)
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(cursor)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitUTF16Surrogate(&code, record: record, low: true)
        code.elseBranch()
        emitUTF16Surrogate(&code, record: record, low: false)
        code.end()
        code.elseBranch()
        code.localGet(record)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        code.end()
        code.op(WasmOpcode.return)
        code.end()

        emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
        code.localTee(record)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitStringIndexFailure(&code, ctx: ctx)
        code.end()
        emitLiteralString(&code, ctx: ctx, "Index ")
        code.localGet(1)
        code.i64Const(14)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, " out of bounds for length ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(record)
        code.i64Const(14)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_string_index_out_of_bounds_exception_new_message")
    }

    private static func emitStringIndexFailure(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitLiteralString(&code, ctx: ctx, "String index out of range")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_string_index_out_of_bounds_exception_new_message")
    }

    static func emitStringUTF16SubstringBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let start = argumentCount, end = start + 1, startByte = start + 2, endByte = start + 3
        let scalar = start + 4, prefix = start + 5, suffix = start + 6, middle = start + 7
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        if argumentCount >= 3 {
            code.localGet(1)
            code.localGet(2)
            code.op(WasmOpcode.i64GtS)
            code.op(WasmOpcode.i32Or)
        }
        code.openIf()
        emitStringIndexFailure(&code, ctx: ctx)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localSet(start)
        if argumentCount >= 3 {
            code.localGet(0)
            code.localGet(2)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.i64Const(1)
            code.op(WasmOpcode.i64Shl)
        }
        code.localSet(end)
        code.localGet(start)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.localGet(end)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitStringIndexFailure(&code, ctx: ctx)
        code.end()
        code.localGet(start)
        code.localGet(end)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(start)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(startByte)
        code.localGet(end)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(endByte)

        code.localGet(start)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf()
        emitUTF16ReadScalar(&code, ctx: ctx, string: 0, cursor: start)
        code.localSet(scalar)
        emitUTF16Surrogate(&code, record: scalar, low: true)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
        code.localSet(prefix)
        code.localGet(startByte)
        code.i64Const(4)
        code.op(WasmOpcode.i64Add)
        code.localSet(startByte)
        code.end()

        code.localGet(end)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf()
        emitUTF16ReadScalar(&code, ctx: ctx, string: 0, cursor: end)
        code.localSet(scalar)
        emitUTF16Surrogate(&code, record: scalar, low: false)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
        code.localSet(suffix)
        code.end()
        code.localGet(0)
        code.localGet(startByte)
        code.localGet(endByte)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
        code.localSet(middle)
        code.localGet(prefix)
        code.localGet(middle)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(suffix)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    /// Convert internal lone-surrogate WTF-8 bytes to the JDK's console
    /// replacement byte. Canonical strings return unchanged without copying.
    static func emitConsolePrintableStringBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let data = 1, size = 2, read = 3, write = 4, buffer = 5, byte = 6, record = 7, object = 8
        emitLoadStringBytes(&code, string: 0, data: data, length: size)
        code.beginCountedLoop(index: read, limit: size, unsigned: true)
        emitByteAt(&code, dataLocal: data, indexLocal: read)
        code.localTee(byte)
        code.i64Const(0xED)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(data)
        code.localGet(size)
        code.localGet(read)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.i64Const((3 << 32) | 0xD800)
        code.op(WasmOpcode.i64Sub)
        code.localTee(record)
        code.i64Const(0x7FF)
        code.op(WasmOpcode.i64LeU)
        code.openIf()
        code.localGet(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(size)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buffer)
        code.localGet(buffer)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(read)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.localGet(read)
        code.localSet(write)
        code.end()
        code.i64Const(0x3F) // '?'
        code.localSet(byte)
        code.localGet(read)
        code.i64Const(2)
        code.op(WasmOpcode.i64Add)
        code.localSet(read)
        code.end()
        code.end()
        code.localGet(buffer)
        code.i64Truthy()
        code.openIf()
        code.localGet(buffer)
        code.localGet(write)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(byte)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.increment(write)
        code.end()
        code.endCountedLoop(index: read)
        code.localGet(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        emitWrapString(&code, ctx: ctx, dataLocal: buffer, charLenLocal: write, byteLenLocal: write, scratchLocal: object)
    }

    /// Packed iterator step, (next cursor << 16) | UTF-16 code unit.
    /// An exhausted input or malformed scalar produces -1.
    static func emitStringUTF16StepBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let record = 2, unit = 3, next = 4, width = 5
        emitUTF16ReadScalar(&code, ctx: ctx, string: 0, cursor: 1)
        code.localTee(record)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(-1)
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(width)
        code.localGet(1)
        code.localGet(width)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.op(WasmOpcode.i64Add)
        code.localSet(next)
        code.localGet(width)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(1)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf()
        emitUTF16Surrogate(&code, record: record, low: true)
        code.localSet(unit)
        code.localGet(next)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(next)
        code.elseBranch()
        emitUTF16Surrogate(&code, record: record, low: false)
        code.localSet(unit)
        code.localGet(1)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(next)
        code.end()
        code.elseBranch()
        code.localGet(record)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.localSet(unit)
        code.end()
        code.localGet(next)
        code.i64Const(16)
        code.op(WasmOpcode.i64Shl)
        code.localGet(unit)
        code.op(WasmOpcode.i64Or)
    }

    /// Count Unicode code points in a checked UTF-16 code-unit span.
    /// A surrogate pair counts as one only if both units lie in the span.
    static func emitStringCodePointCountBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let length = argumentCount, start = length + 1, end = length + 2
        let index = length + 3, cursor = length + 4, record = length + 5
        let unit = length + 6, previousHigh = length + 7, count = length + 8
        // Like Native, this bridge accepts a String carrier, not an
        // arbitrary CharSequence object with a different storage layout.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
        code.localSet(length)
        if argumentCount >= 2 { code.localGet(1) } else { code.i64Const(0) }
        code.localSet(start)
        code.localGet(argumentCount >= 3 ? 2 : length)
        code.localSet(end)
        code.localGet(start)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(start)
        code.localGet(end)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(end)
        code.localGet(length)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        for (offset, text) in [(start, "startIndex="), (end, ", endIndex="), (length, ", length=")] {
            emitLiteralString(&code, ctx: ctx, text)
            if offset != start {
                emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            }
            code.localGet(offset)
            code.i64Const(14) // raw signed Int diagnostic
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        }
        emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
        code.end()
        code.localGet(start)
        code.localSet(index)
        code.localGet(0)
        code.localGet(start)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localSet(cursor)
        code.beginCountedLoop(index: index, limit: end, unsigned: false)
        code.localGet(0)
        code.localGet(cursor)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.localTee(record)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(record)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.localSet(unit)
        code.localGet(previousHigh)
        code.i64Truthy()
        code.localGet(unit)
        code.i64Const(0xDC00)
        code.op(WasmOpcode.i64GeU)
        code.op(WasmOpcode.i32And)
        code.localGet(unit)
        code.i64Const(0xDFFF)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.increment(count)
        code.end()
        code.localGet(unit)
        code.i64Const(0xD800)
        code.op(WasmOpcode.i64GeU)
        code.localGet(unit)
        code.i64Const(0xDBFF)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.localSet(previousHigh)
        code.localGet(record)
        code.i64Const(16)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(cursor)
        code.endCountedLoop(index: index)
        code.localGet(count)
    }

    /// Kotlin String.compareTo returns the first differing UTF-16 unit's
    /// difference, or the length difference when one string is a prefix.
    /// The private sorting helper has a separate three-way result contract.
    static func emitStringCompareUTF16Body(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let aCursor = argumentCount, bCursor = argumentCount + 1
        let aRecord = argumentCount + 2, bRecord = argumentCount + 3
        let diff = argumentCount + 4
        code.openBlock()
        code.openLoop()
        for (string, cursor, record) in [(0, aCursor, aRecord), (1, bCursor, bRecord)] {
            code.localGet(string)
            code.localGet(cursor)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(record)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.brIf(1)
        }
        for record in [aRecord, bRecord] {
            code.localGet(record)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
        }
        code.op(WasmOpcode.i64Sub)
        code.localTee(diff)
        code.i64Truthy()
        code.openIf()
        code.localGet(diff)
        code.op(WasmOpcode.return)
        code.end()
        for (record, cursor) in [(aRecord, aCursor), (bRecord, bCursor)] {
            code.localGet(record)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(cursor)
        }
        code.br(0)
        code.end()
        code.end()
        for string in [0, 1] {
            emitStringLogicalLength(&code, ctx: ctx, stringLocal: string)
        }
        code.op(WasmOpcode.i64Sub)
    }

    static func emitStringUTF16MatchesBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        // string, cursor, needle (String or Char), isChar, ignoreCase.
        let needleCursor = 5, aRecord = 6, bRecord = 7, a = 8, b = 9
        let aNext = 10, bNext = 11
        code.openLoop()
        code.localGet(3)
        code.i64Truthy()
        code.openIf()
        code.localGet(2)
        code.localSet(b)
        code.elseBranch()
        code.localGet(2)
        code.localGet(needleCursor)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.localTee(bRecord)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        // Distinguish an actual end cursor from a malformed prior producer.
        code.localGet(needleCursor)
        code.i64Const(1)
        code.op(WasmOpcode.i64ShrU)
        emitLoadAt(&code, baseLocal: 2, byteOffset: 16)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(bRecord)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.localSet(b)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.localTee(aRecord)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(0)
        code.localGet(aRecord)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.localSet(a)
        code.localGet(3)
        code.i64Truthy()
        code.localGet(4)
        code.i64Truthy()
        code.op(WasmOpcode.i32And)
        code.openIf()
        // Char needles follow Char.equals: raw equality, simple uppercase,
        // then lowercase of those uppercase units. The public aliases preserve
        // unchanged units (including isolated surrogates), unlike the raw
        // case-data bridge's -1 sentinel.
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        for unit in [a, b] {
            code.localGet(unit)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_upper", 1)
            code.localSet(unit)
        }
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        for unit in [a, b] {
            code.localGet(unit)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_lower", 1)
            code.localSet(unit)
        }
        code.end()
        code.end()
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(4)
        code.i64Truthy()
        code.openIf()
        // String matching combines complete supplementary pairs only when
        // both pairs are contained in this comparison span. A Char needle
        // took its one-code-unit path above.
        for unit in [a, b] {
            code.localGet(unit)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64LeU)
        }
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (string, record, next) in [(0, aRecord, aNext), (2, bRecord, bNext)] {
            code.localGet(string)
            code.localGet(record)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(next)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            code.i64Const(0xDC00)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64LeU)
        }
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (unit, record, next) in [(a, aRecord, aNext), (b, bRecord, bNext)] {
            code.localGet(unit)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(10)
            code.op(WasmOpcode.i64Shl)
            code.localGet(next)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            code.i64Const(0xDC00)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i64Add)
            code.i64Const(0x10000)
            code.op(WasmOpcode.i64Add)
            code.localSet(unit)
            code.localGet(next)
            code.localSet(record)
        }
        code.end()
        code.end()
        // Use the existing full scalar mappings; a missing mapping or an
        // isolated surrogate keeps its original value. Match the Native
        // equality order: exact, uppercase, then lowercase of uppercase.
        for bridge in ["__kk_char_uppercase_code", "__kk_char_lowercase_code"] {
            code.localGet(a)
            code.localGet(b)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            for unit in [a, b] {
                code.localGet(unit)
                emitHelperCall(&code, ctx: ctx, bridge, 1)
                code.localTee(aNext)
                code.i64Const(0)
                code.op(WasmOpcode.i64GeS)
                code.openIf()
                code.localGet(aNext)
                code.localSet(unit)
                code.end()
            }
            code.end()
        }
        code.end()
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        code.localGet(3)
        code.i64Truthy()
        code.returnIf(1)
        for (input, output) in [(aRecord, 1), (bRecord, needleCursor)] {
            code.localGet(input)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(output)
        }
        code.br(0)
        code.end()
        code.i64Const(0)
    }

    static func emitStringUTF16IndexBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int,
        backwards: Bool, hasStart: Bool, charNeedle: Bool
    ) {
        let length = argumentCount, start = length + 1, index = length + 2
        let cursor = length + 3, result = length + 4
        emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
        code.localTee(length)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.returnIf(-1)
        if hasStart {
            code.localGet(2)
        } else {
            code.localGet(length)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
        }
        code.localSet(start)
        code.localGet(start)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        if backwards {
            code.i64Const(-1)
            code.op(WasmOpcode.return)
        } else {
            code.i64Const(0)
            code.localSet(start)
        }
        code.end()
        // Folded String searches use the generic Kotlin scan bounds. Unlike
        // exact searches, an empty needle is not clamped to the end when the
        // explicit start is too large, and backwards scans end at lastIndex.
        // Nonempty needles cannot match at length or beyond in either mode.
        let ignoreCase = hasStart ? 3 : 2
        if hasStart && !charNeedle && ignoreCase < argumentCount {
            code.localGet(ignoreCase)
            code.i64Truthy()
            code.openIf()
            code.localGet(start)
            code.localGet(length)
            code.op(backwards ? WasmOpcode.i64GeS : WasmOpcode.i64GtS)
            code.openIf()
            if backwards {
                code.localGet(length)
                code.i64Const(1)
                code.op(WasmOpcode.i64Sub)
                code.localTee(start)
                code.i64Const(0)
                code.op(WasmOpcode.i64LtS)
                code.returnIf(-1)
            } else {
                code.i64Const(-1)
                code.op(WasmOpcode.return)
            }
            code.end()
            code.end()
        }
        code.localGet(start)
        code.localGet(length)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(length)
        code.localSet(start)
        code.end()
        if !backwards {
            code.localGet(start)
            code.localSet(index)
            code.localGet(0)
            code.localGet(start)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
            code.localSet(cursor)
        }
        code.i64Const(-1)
        code.localSet(result)
        code.openBlock()
        code.openLoop()
        code.localGet(index)
        code.localGet(backwards ? start : length)
        code.op(WasmOpcode.i64GtS)
        code.brIf(1)
        code.localGet(0)
        code.localGet(cursor)
        code.localGet(1)
        code.i64Const(charNeedle ? 1 : 0)
        if ignoreCase < argumentCount {
            code.localGet(ignoreCase)
        } else {
            code.i64Const(0)
        }
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_matches", 5)
        code.i64Truthy()
        code.openIf()
        code.localGet(index)
        if backwards {
            code.localSet(result)
        } else {
            code.op(WasmOpcode.return)
        }
        code.end()
        code.localGet(index)
        code.localGet(length)
        code.op(WasmOpcode.i64Eq)
        code.brIf(1)
        code.localGet(0)
        code.localGet(cursor)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.i64Const(16)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(cursor)
        code.endCountedLoop(index: index)
        code.localGet(result)
    }

    static func emitStringCopyIntoCharArrayBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let count = 5, current = 6, target = 7, step = 8
        for array in [0, 3] {
            code.localGet(array)
            code.op(WasmOpcode.i64Eqz)
            code.localGet(array)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
            code.returnIf(0)
        }
        for offset in [1, 4] {
            code.localGet(offset)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.returnIf(0)
        }
        code.localGet(1)
        code.localGet(2)
        code.op(WasmOpcode.i64GeS)
        code.returnIf(0)
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(count)
        emitLoadAt(&code, baseLocal: 3, byteOffset: L.metaOffset)
        code.localGet(4)
        code.op(WasmOpcode.i64Sub)
        code.localGet(count)
        code.op(WasmOpcode.i64LtS)
        code.returnIf(0)
        // Validate the real logical endpoint before writing any destination.
        code.localGet(0)
        code.localGet(2)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(0)
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localSet(current)
        code.localGet(4)
        code.localSet(target)
        code.openBlock()
        code.openLoop()
        code.localGet(count)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(0)
        code.localGet(current)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.localSet(step)
        code.localGet(3)
        code.localGet(target)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(step)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.i64Store(offset: 0)
        code.localGet(step)
        code.i64Const(16)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(current)
        code.increment(target)
        code.localGet(count)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(count)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    static func emitCharArrayRangeToStringBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let index = 3, count = 4, buffer = 5, byteIndex = 6
        let unit = 7, following = 8, output = 9, width = 10
        func emptyIf(_ code: inout WasmCode) {
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "")
            code.op(WasmOpcode.return)
            code.end()
        }
        func getUnit(_ code: inout WasmCode, at local: Int, advance: Int64) {
            code.localGet(0)
            code.localGet(local)
            if advance != 0 {
                code.i64Const(advance)
                code.op(WasmOpcode.i64Add)
            }
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.i64Load(offset: 0)
        }
        emitIsNullish(&code, local: 0)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(1)
        code.localGet(2)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32Or)
        emptyIf(&code)
        code.localGet(2)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.op(WasmOpcode.i64GtS)
        emptyIf(&code)
        // A UTF-16 unit needs at most three transport bytes, and a valid
        // pair is four rather than six. A larger result cannot fit wasm32.
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.localTee(count)
        code.i64Const(0xFFFF_FFFF / 3)
        code.op(WasmOpcode.i64GtU)
        emptyIf(&code)
        code.localGet(count)
        code.i64Const(3)
        code.op(WasmOpcode.i64Mul)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buffer)
        code.localGet(1)
        code.localSet(index)
        code.beginCountedLoop(index: index, limit: 2, unsigned: false)
        getUnit(&code, at: index, advance: 0)
        code.localSet(unit)
        code.openBlock()
        code.localGet(index)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localGet(2)
        code.op(WasmOpcode.i64GeS)
        code.brIf(0)
        code.localGet(unit)
        code.i64Const(0xD800)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(0x3FF)
        code.op(WasmOpcode.i64GtU)
        code.brIf(0)
        getUnit(&code, at: index, advance: 1)
        code.i64Const(0xDC00)
        code.op(WasmOpcode.i64Sub)
        code.localTee(following)
        code.i64Const(0x3FF)
        code.op(WasmOpcode.i64GtU)
        code.brIf(0)
        code.localGet(unit)
        code.i64Const(0xD800)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(10)
        code.op(WasmOpcode.i64Shl)
        code.localGet(following)
        code.op(WasmOpcode.i64Add)
        code.i64Const(0x10000)
        code.op(WasmOpcode.i64Add)
        code.localSet(unit)
        emitFourByteUTF8Scalar(&code, buffer: buffer, byteOffset: byteIndex, scalar: unit)
        code.localGet(byteIndex)
        code.i64Const(4)
        code.op(WasmOpcode.i64Add)
        code.localSet(byteIndex)
        code.localGet(index)
        code.i64Const(2)
        code.op(WasmOpcode.i64Add)
        code.localSet(index)
        code.br(1)
        code.end()
        code.localGet(buffer)
        code.localGet(byteIndex)
        code.op(WasmOpcode.i64Add)
        code.localSet(output)
        emitCharToUtf8(&code, charLocal: unit, bufLocal: output, lenLocal: width)
        code.localGet(byteIndex)
        code.localGet(width)
        code.op(WasmOpcode.i64Add)
        code.localSet(byteIndex)
        code.endCountedLoop(index: index)
        emitWrapString(&code, ctx: ctx, dataLocal: buffer, charLenLocal: byteIndex, byteLenLocal: byteIndex, scratchLocal: output)
    }

    /// Encode a checked UTF-16 span as UTF-8 or the complete String using its
    /// explicit Charset tag. Count the exact bytes first, then fill fresh
    /// signed ByteArray storage, pairing surrogates only within the span.
    static func emitStringEncodeUTF16SpanBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, explicitCharset: Bool = false
    ) {
        let length = 3, startCursor = 4, cursor = 5, index = 6, record = 7
        let scalar = 8, following = 9, width = 10, byteCount = 11
        let array = 12, written = 13, shift = 14
        // In the explicit-charset ABI the second word is the tag. Save it
        // and reuse the UTF-16 span machinery for the complete string.
        let tag = 15
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
        code.localSet(length)
        if explicitCharset {
            code.localGet(1)
            code.localSet(tag)
            code.i64Const(0)
            code.localSet(1)
            code.localGet(length)
            code.localSet(2)
        }
        // The ordinary Kotlin wrapper diagnoses bounds before entering this
        // nonthrowing ABI; defensively trap on invalid raw bridge inputs.
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(2)
        code.localGet(length)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localTee(startCursor)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()

        func nextScalar(_ code: inout WasmCode) {
            code.localGet(0)
            code.localGet(cursor)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(record)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            code.localGet(record)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            code.localSet(scalar)
            code.localGet(record)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(cursor)
            code.increment(index)
            // A high surrogate may consume the next code unit, but never
            // cross the endIndex boundary. Otherwise encode it as '?'.
            code.openBlock()
            code.localGet(scalar)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64GtU)
            code.brIf(0)
            code.localGet(index)
            code.localGet(2)
            code.op(WasmOpcode.i64GeS)
            code.brIf(0)
            code.localGet(0)
            code.localGet(cursor)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(record)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            code.localGet(record)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            code.i64Const(0xDC00)
            code.op(WasmOpcode.i64Sub)
            code.localTee(following)
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64GtU)
            code.brIf(0)
            code.localGet(scalar)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(10)
            code.op(WasmOpcode.i64Shl)
            code.localGet(following)
            code.op(WasmOpcode.i64Add)
            code.i64Const(0x10000)
            code.op(WasmOpcode.i64Add)
            code.localSet(scalar)
            code.localGet(record)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(cursor)
            code.increment(index)
            code.end()
            // JDK's default UTF-8 encoder uses ASCII '?' for both isolated
            // halves and a half selected from a supplementary scalar.
            code.localGet(scalar)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(0x7FF)
            code.op(WasmOpcode.i64LeU)
            code.openIf()
            if explicitCharset {
                code.localGet(tag)
                code.i64Const(2)
                code.op(WasmOpcode.i64LeU)
                code.openIf(result: .i64)
                code.i64Const(63)
                code.elseBranch()
                // UTF-16/UTF-32 and Native's unknown-tag UTF-8 fallback
                // replace malformed UTF-16 with U+FFFD.
                code.i64Const(0xFFFD)
                code.end()
            } else {
                code.i64Const(63)
            }
            code.localSet(scalar)
            code.end()
            if explicitCharset {
                code.openBlock()
                // ISO-8859-1 / US-ASCII: one byte per scalar, with '?' for
                // anything not representable (a surrogate pair is one scalar).
                code.localGet(tag)
                code.i64Const(1)
                code.op(WasmOpcode.i64Sub)
                code.i64Const(1)
                code.op(WasmOpcode.i64LeU)
                code.openIf()
                code.localGet(scalar)
                code.localGet(tag)
                code.i64Const(1)
                code.op(WasmOpcode.i64Eq)
                code.openIf(result: .i64)
                code.i64Const(255)
                code.elseBranch()
                code.i64Const(127)
                code.end()
                code.op(WasmOpcode.i64GtU)
                code.openIf()
                code.i64Const(63)
                code.localSet(scalar)
                code.end()
                code.i64Const(1)
                code.localSet(width)
                code.br(1)
                code.end()
                // UTF-16: represent a supplementary scalar as a packed
                // high/low code-unit pair, then emit two or four bytes.
                code.localGet(tag)
                code.i64Const(3)
                code.op(WasmOpcode.i64Sub)
                code.i64Const(2)
                code.op(WasmOpcode.i64LeU)
                code.openIf()
                code.i64Const(2)
                code.localSet(width)
                code.localGet(scalar)
                code.i64Const(0x10000)
                code.op(WasmOpcode.i64GeU)
                code.openIf()
                code.localGet(scalar)
                code.i64Const(0x10000)
                code.op(WasmOpcode.i64Sub)
                code.localTee(following)
                code.i64Const(10)
                code.op(WasmOpcode.i64ShrU)
                code.i64Const(0xD800)
                code.op(WasmOpcode.i64Add)
                code.i64Const(16)
                code.op(WasmOpcode.i64Shl)
                code.localGet(following)
                code.i64Const(0x3FF)
                code.op(WasmOpcode.i64And)
                code.i64Const(0xDC00)
                code.op(WasmOpcode.i64Add)
                code.op(WasmOpcode.i64Or)
                code.localSet(scalar)
                code.i64Const(4)
                code.localSet(width)
                code.end()
                code.br(1)
                code.end()
                // UTF-32: one four-byte word per scalar.
                code.localGet(tag)
                code.i64Const(6)
                code.op(WasmOpcode.i64Sub)
                code.i64Const(2)
                code.op(WasmOpcode.i64LeU)
                code.openIf()
                code.i64Const(4)
                code.localSet(width)
                code.br(1)
                code.end()
            }
            code.i64Const(1)
            code.localSet(width)
            for threshold: Int64 in [0x80, 0x800, 0x10000] {
                code.localGet(scalar)
                code.i64Const(threshold)
                code.op(WasmOpcode.i64GeU)
                code.openIf()
                code.increment(width)
                code.end()
            }
            if explicitCharset { code.end() }
        }
        func startPass(_ code: inout WasmCode) {
            code.localGet(startCursor)
            code.localSet(cursor)
            code.localGet(1)
            code.localSet(index)
            code.beginCountedLoop(index: index, limit: 2, unsigned: false)
            nextScalar(&code)
        }
        func finishPass(_ code: inout WasmCode) {
            code.br(0)
            code.end()
            code.end()
        }
        // Java UTF-16 emits a BOM only for a nonempty input. UTF-16BE,
        // UTF-16LE, and all UTF-32 variants never add one.
        func emitBOMCondition(_ code: inout WasmCode) {
            code.localGet(tag)
            code.i64Const(3)
            code.op(WasmOpcode.i64Eq)
            code.localGet(length)
            code.op(WasmOpcode.i64Eqz)
            code.op(WasmOpcode.i32Eqz)
            code.op(WasmOpcode.i32And)
        }
        if explicitCharset {
            emitBOMCondition(&code)
            code.openIf()
            code.i64Const(2)
            code.localSet(byteCount)
            code.end()
        }
        startPass(&code)
        code.localGet(byteCount)
        code.localGet(width)
        code.op(WasmOpcode.i64Add)
        code.localSet(byteCount)
        finishPass(&code)
        code.localGet(byteCount)
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(array)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitStoreAtConst(
            &code, baseLocal: array, byteOffset: L.typeIDOffset,
            value: stableNominalTypeID("kotlin.ByteArray")
        )
        // Narrow the emitted value to a signed byte before
        // writing its i64 primitive-array slot.
        func writeByte(_ code: inout WasmCode, value: (inout WasmCode) -> Void) {
            code.localGet(array)
            code.localGet(written)
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            value(&code)
            code.i64Const(128)
            code.op(WasmOpcode.i64Xor)
            code.i64Const(128)
            code.op(WasmOpcode.i64Sub)
            code.i64Store(offset: 0)
            code.increment(written)
        }
        if explicitCharset {
            emitBOMCondition(&code)
            code.openIf()
            writeByte(&code) { $0.i64Const(0xFE) }
            writeByte(&code) { $0.i64Const(0xFF) }
            code.end()
        }
        startPass(&code)
        if explicitCharset {
            code.openBlock()
            code.localGet(tag)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(7)
            code.op(WasmOpcode.i64LeU)
            code.openIf()
            code.localGet(width)
            code.localSet(shift)
            code.openBlock()
            code.openLoop()
            code.localGet(shift)
            code.op(WasmOpcode.i64Eqz)
            code.brIf(1)
            code.localGet(shift)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(shift)
            writeByte(&code) {
                $0.localGet(scalar)
                $0.localGet(tag)
                $0.i64Const(5)
                $0.op(WasmOpcode.i64Eq)
                $0.openIf(result: .i64)
                // UTF-16LE reverses bytes within each UTF-16 code unit.
                $0.localGet(shift)
                $0.i64Const(1)
                $0.op(WasmOpcode.i64Xor)
                $0.elseBranch()
                $0.localGet(tag)
                $0.i64Const(8)
                $0.op(WasmOpcode.i64Eq)
                $0.openIf(result: .i64)
                // UTF-32LE reverses all four bytes.
                $0.i64Const(3)
                $0.localGet(shift)
                $0.op(WasmOpcode.i64Sub)
                $0.elseBranch()
                $0.localGet(shift)
                $0.end()
                $0.end()
                $0.i64Const(8)
                $0.op(WasmOpcode.i64Mul)
                $0.op(WasmOpcode.i64ShrU)
                $0.i64Const(255)
                $0.op(WasmOpcode.i64And)
            }
            code.br(0)
            code.end()
            code.end()
            code.br(1)
            code.end()
        }
        code.localGet(width)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        writeByte(&code) { $0.localGet(scalar) }
        code.elseBranch()
        code.localGet(width)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(6)
        code.op(WasmOpcode.i64Mul)
        code.localSet(shift)
        writeByte(&code) {
            $0.localGet(width)
            $0.i64Const(2)
            $0.op(WasmOpcode.i64Eq)
            $0.openIf(result: .i64)
            $0.i64Const(0xC0)
            $0.elseBranch()
            $0.localGet(width)
            $0.i64Const(3)
            $0.op(WasmOpcode.i64Eq)
            $0.openIf(result: .i64)
            $0.i64Const(0xE0)
            $0.elseBranch()
            $0.i64Const(0xF0)
            $0.end()
            $0.end()
            $0.localGet(scalar)
            $0.localGet(shift)
            $0.op(WasmOpcode.i64ShrU)
            $0.op(WasmOpcode.i64Or)
        }
        code.openBlock()
        code.openLoop()
        code.localGet(shift)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(shift)
        code.i64Const(6)
        code.op(WasmOpcode.i64Sub)
        code.localSet(shift)
        writeByte(&code) {
            $0.localGet(scalar)
            $0.localGet(shift)
            $0.op(WasmOpcode.i64ShrU)
            $0.i64Const(0x3F)
            $0.op(WasmOpcode.i64And)
            $0.i64Const(0x80)
            $0.op(WasmOpcode.i64Or)
        }
        code.br(0)
        code.end()
        code.end()
        code.end()
        if explicitCharset { code.end() }
        finishPass(&code)
        code.localGet(array)
    }

    // Internal search, trim and split pass UTF-8 byte offsets, not Kotlin Char indices.
    static func emitStringByteSliceBody(_ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int) {
        let d = argumentCount, e = argumentCount + 1, obj = argumentCount + 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(d)
        if argumentCount >= 3 {
            code.localGet(2)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        }
        code.localSet(e)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        code.localGet(e)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(e)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "String index out of range")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_string_index_out_of_bounds_exception_new_message")
        code.end()
        code.localGet(d)
        code.localGet(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(d)
        code.localGet(e)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(e)
        emitWrapString(&code, ctx: ctx, dataLocal: d, charLenLocal: e, byteLenLocal: e, scratchLocal: obj)
    }

    static func emitStringRepeatBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let data = argumentCount, len = argumentCount + 1, buf = argumentCount + 2
        let i = argumentCount + 3, written = argumentCount + 4, leftBytes = argumentCount + 5
        let cursor = argumentCount + 6, high = argumentCount + 7, low = argumentCount + 8
        let scalar = argumentCount + 9
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Count 'n' must be non-negative, but was ")
        code.localGet(1)
        code.i64Const(14) // Int
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ".")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        emitLoadStringBytes(&code, string: 0, data: data, length: len)
        code.localGet(len)
        code.localGet(1)
        code.op(WasmOpcode.i64Mul)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localTee(written)
        code.localSet(i)
        code.openBlock()
        // An empty source contributes no bytes regardless of count.
        code.localGet(len)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(0)
        code.openLoop()
        code.localGet(i)
        code.localGet(1)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(buf)
        code.localGet(written)
        code.localTee(leftBytes)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(data)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(len)
        code.op(WasmOpcode.i32WrapI64)
        code.memoryCopy()
        code.localGet(leftBytes)
        code.localGet(len)
        code.op(WasmOpcode.i64Add)
        code.localSet(written)
        emitCanonicalizeConcatBoundary(
            &code, ctx: ctx, buffer: buf, leftBytes: leftBytes, rightBytes: len,
            total: written, cursor: cursor, high: high, low: low, scalar: scalar
        )
        code.endCountedLoop(index: i)
        let charLength = leftBytes
        emitLoadAt(&code, baseLocal: 0, byteOffset: 8)
        code.localGet(1)
        code.op(WasmOpcode.i64Mul)
        code.localSet(charLength)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: charLength, byteLenLocal: written, scratchLocal: cursor)
    }

    static func emitStringTrimBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int,
        trimStart: Bool = true, trimEnd: Bool = true
    ) {
        let data = argumentCount, len = argumentCount + 1
        let i = argumentCount + 2, j = argumentCount + 3
        let record = argumentCount + 4, scalar = argumentCount + 5, cursor = argumentCount + 6
        func readWhitespace(at offset: Int, end: Int) {
            code.localGet(data)
            code.localGet(end)
            code.localGet(offset)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
            code.localTee(record)
            code.op(WasmOpcode.i64Eqz)
            code.brIf(1)
            code.localGet(record)
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
            code.localSet(scalar)
            emitScalarIsKotlinWhitespace(&code, ctx: ctx, scalar: scalar)
            code.op(WasmOpcode.i32Eqz)
            code.brIf(1)
        }
        emitLoadStringBytes(&code, string: 0, data: data, length: len)
        code.i64Const(0)
        code.localSet(i)
        code.localGet(len)
        code.localSet(j)
        if trimStart {
            code.beginCountedLoop(index: i, limit: j, unsigned: true)
            readWhitespace(at: i, end: j)
            code.localGet(i)
            code.localGet(record)
            code.i64Const(32)
            code.op(WasmOpcode.i64ShrU)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
            code.br(0)
            code.end()
            code.end()
        }
        if trimEnd {
            code.openBlock()
            code.openLoop()
            code.localGet(j)
            code.localGet(i)
            code.op(WasmOpcode.i64LeU)
            code.brIf(1)
            // Scan backwards over at most three continuation bytes for a
            // valid WTF-8 scalar, keeping trimEnd proportional to the suffix.
            code.localGet(j)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(cursor)
            code.openBlock()
            code.openLoop()
            code.localGet(cursor)
            code.localGet(i)
            code.op(WasmOpcode.i64LeU)
            code.brIf(1)
            emitByteAt(&code, dataLocal: data, indexLocal: cursor)
            code.i64Const(0xC0)
            code.op(WasmOpcode.i64And)
            code.i64Const(0x80)
            code.op(WasmOpcode.i64Ne)
            code.brIf(1)
            code.localGet(j)
            code.localGet(cursor)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(4)
            code.op(WasmOpcode.i64GeU)
            code.brIf(1)
            code.localGet(cursor)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(cursor)
            code.br(0)
            code.end()
            code.end()
            readWhitespace(at: cursor, end: j)
            // A malformed trailing sequence is not a trim candidate.
            code.localGet(cursor)
            code.localGet(record)
            code.i64Const(32)
            code.op(WasmOpcode.i64ShrU)
            code.op(WasmOpcode.i64Add)
            code.localGet(j)
            code.op(WasmOpcode.i64Ne)
            code.brIf(1)
            code.localGet(cursor)
            code.localSet(j)
            code.br(0)
            code.end()
            code.end()
        }
        // The full-range String subsequence retains the receiver. An empty
        // trimStart/trimEnd instead follows their empty-result path.
        code.localGet(i)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(j)
        code.localGet(len)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        if !(trimStart && trimEnd) {
            code.localGet(len)
            code.i64Truthy()
            code.op(WasmOpcode.i32And)
        }
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(i)
        code.localGet(j)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
    }

    static func emitStringIndexOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        charNeedle: Bool
    ) {
        let base = argumentCount
        let sd = base, sl = base + 1, nd = base + 2, nl = base + 3
        let i = base + 4, j = base + 5, a = base + 6, b = base + 7, res = base + 8
        emitLoadStringBytes(&code, string: 0, data: sd, length: sl)
        emitLoadByteSearchNeedle(&code, ctx: ctx, charNeedle: charNeedle, data: nd, length: nl)
        code.localGet(2)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.i64Const(0)
        code.localSet(2)
        code.end()
        code.i64Const(-1)
        code.localSet(res)
        code.localGet(2)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(sl)
        code.localGet(nl)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.brIf(1)
        code.i64Const(0)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.localGet(nl)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.localGet(i)
        code.localSet(res)
        code.br(4)
        code.end()
        code.localGet(i)
        code.localGet(j)
        code.op(WasmOpcode.i64Add)
        code.localSet(a)
        emitByteAt(&code, dataLocal: sd, indexLocal: a)
        code.localSet(a)
        emitByteAt(&code, dataLocal: nd, indexLocal: j)
        code.localSet(b)
        code.localGet(3)
        code.i64Truthy()
        code.openIf()
        emitAsciiCase(&code, local: a)
        emitAsciiCase(&code, local: b)
        code.end()
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.br(2)
        code.end()
        code.endCountedLoop(index: j)
        code.endCountedLoop(index: i)
        code.localGet(res)
    }

    /// byte scan. `hasStart` selects the parameter layout — the no-start
    /// overloads and their `$default` shims put ignoreCase at index 2.
    static func emitStringLastIndexOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        hasStart: Bool,
        charNeedle: Bool
    ) {
        let base = argumentCount
        let sd = base, sl = base + 1, nd = base + 2, nl = base + 3
        let i = base + 4, j = base + 5, a = base + 6, b = base + 7
        let res = base + 8
        let icParam = hasStart ? 3 : 2
        emitLoadStringBytes(&code, string: 0, data: sd, length: sl)
        emitLoadByteSearchNeedle(&code, ctx: ctx, charNeedle: charNeedle, data: nd, length: nl)
        code.localGet(sl)
        code.localGet(nl)
        code.op(WasmOpcode.i64Sub)
        code.localSet(i)
        if hasStart {
            code.localGet(2)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.returnIf(-1)
            code.localGet(2)
            code.localGet(i)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            code.localGet(2)
            code.localSet(i)
            code.end()
        }
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.returnIf(-1)
        code.i64Const(-1)
        code.localSet(res)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.brIf(1)
        code.i64Const(0)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.localGet(nl)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.localGet(i)
        code.localSet(res)
        code.br(4)
        code.end()
        code.localGet(i)
        code.localGet(j)
        code.op(WasmOpcode.i64Add)
        code.localSet(a)
        emitByteAt(&code, dataLocal: sd, indexLocal: a)
        code.localSet(a)
        emitByteAt(&code, dataLocal: nd, indexLocal: j)
        code.localSet(b)
        code.localGet(icParam)
        code.i64Truthy()
        code.openIf()
        emitAsciiCase(&code, local: a)
        emitAsciiCase(&code, local: b)
        code.end()
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.br(2)
        code.end()
        code.endCountedLoop(index: j)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(res)
    }

    static func emitStringContainsBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        let charNeedle = name.contains("_char")
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        if name.hasSuffix("_ic") {
            code.localGet(2)
        } else {
            code.i64Const(0)
        }
        code.call(ctx.emittedHelperIndex(
            for: charNeedle ? "__kk_wasm_string_index_of_char" : "__kk_wasm_string_index_of",
            argumentCount: 4
        ))
        code.i64Const(0)
        code.op(WasmOpcode.i64GeS)
        code.i64ExtendFromComparison()
    }

    /// Prefix/suffix comparisons use logical UTF-16 offsets; in particular
    /// a Char needle may match either half of a supplementary scalar.
    static func emitStringPrefixSuffixBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int, name: String
    ) {
        let suffix = name.contains("ends_with")
        let hasStart = name.hasSuffix("_at")
        let charNeedle = name.hasSuffix("_char")
        let cursor = argumentCount
        if suffix {
            emitStringLogicalLength(&code, ctx: ctx, stringLocal: 0)
            if charNeedle {
                code.i64Const(1)
            } else {
                emitStringLogicalLength(&code, ctx: ctx, stringLocal: 1)
            }
            code.op(WasmOpcode.i64Sub)
        } else if hasStart {
            code.localGet(2)
        } else {
            code.i64Const(0)
        }
        code.localTee(cursor)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.returnIf(0)
        code.localGet(0)
        code.localGet(cursor)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.localTee(cursor)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.returnIf(0)
        code.localGet(0)
        code.localGet(cursor)
        code.localGet(1)
        code.i64Const(charNeedle ? 1 : 0)
        let ignoreCase = hasStart ? 3 : 2
        if ignoreCase < argumentCount {
            code.localGet(ignoreCase)
        } else {
            code.i64Const(0)
        }
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_matches", 5)
    }

    private static func emitEmptyNeedleReplace(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount b: Int
    ) {
        let sourceEnd = b + 1, cursor = b + 2, insertionCursor = b + 3, insertionEnd = b + 5
        let buffer = b + 6, unit = b + 7, previous = b + 8, bytes = b + 9, units = b + 10
        let width = b + 11, object = b + 12, first = b + 13, scratch = b + 14

        func trapIfTrue() {
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
        }
        for (data, end) in [(b, sourceEnd), (b + 4, insertionEnd)] {
            code.localGet(end)
            code.i64Const(Int64(UInt32.max))
            code.op(WasmOpcode.i64GtU)
            code.localGet(data)
            code.i64Const(1 << 32)
            code.localGet(end)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i64GtU)
            code.op(WasmOpcode.i32Or)
            trapIfTrue()
            code.localGet(end)
            code.i64Const(1)
            code.op(WasmOpcode.i64Shl)
            code.localSet(end)
        }
        let insertionBytes = b, insertionUnits = b + 4

        func step(_ string: Int, _ position: Int) {
            code.localGet(string)
            code.localGet(position)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(unit)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            trapIfTrue()
            code.localGet(unit)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(position)
            code.localGet(unit)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            code.localSet(unit)
        }
        func isPair(_ high: Int, _ low: Int) {
            for (local, start) in [(high, Int64(0xD800)), (low, Int64(0xDC00))] {
                code.localGet(local)
                code.i64Const(start)
                code.op(WasmOpcode.i64Sub)
                code.i64Const(0x3FF)
                code.op(WasmOpcode.i64LeU)
            }
            code.op(WasmOpcode.i32And)
        }
        func discountPair(_ high: Int, _ low: Int) {
            isPair(high, low)
            code.i64ExtendFromComparison()
            code.i64Const(1)
            code.op(WasmOpcode.i64Shl)
            code.op(WasmOpcode.i64Sub)
        }
        func countUnits(_ string: Int, end: Int, consume: () -> Void) {
            code.i64Const(0)
            code.localSet(cursor)
            code.beginCountedLoop(index: cursor, limit: end, unsigned: true)
            step(string, cursor)
            code.localGet(bytes)
            emitCharUTF8Width(&code, charLocal: unit)
            code.op(WasmOpcode.i64Add)
            discountPair(previous, unit)
            consume()
            code.localSet(bytes)
            code.increment(units)
            code.localGet(units)
            code.i64Const(Int64(Int32.max))
            code.op(WasmOpcode.i64GtU)
            trapIfTrue()
            code.br(0)
            code.end()
            code.end()
        }
        countUnits(2, end: insertionEnd) {
            code.localGet(units)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.localGet(unit)
            code.localSet(first)
            code.end()
            code.localGet(unit)
            code.localSet(previous)
        }
        code.localGet(bytes)
        code.localSet(insertionBytes)
        code.localGet(units)
        code.localSet(insertionUnits)
        countUnits(0, end: sourceEnd) {
            discountPair(unit, first)
            code.localGet(insertionBytes)
            code.op(WasmOpcode.i64Add)
            code.localGet(units)
            code.localGet(insertionUnits)
            code.op(WasmOpcode.i64Add)
            code.localSet(units)
            code.localGet(insertionUnits)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.localGet(unit)
            code.localSet(previous)
            code.end()
        }
        code.localGet(units)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(bytes)
        code.i64Const(32)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localTee(object)
        code.i64Const(32)
        code.op(WasmOpcode.i64Add)
        code.localSet(buffer)
        let written = insertionBytes
        for local in [cursor, insertionCursor, previous, written] {
            code.i64Const(0)
            code.localSet(local)
        }
        code.openBlock()
        code.openLoop()
        code.localGet(insertionCursor)
        code.localGet(insertionEnd)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        step(2, insertionCursor)
        code.elseBranch()
        code.localGet(cursor)
        code.localGet(sourceEnd)
        code.op(WasmOpcode.i64GeU)
        code.brIf(2)
        step(0, cursor)
        code.i64Const(0)
        code.localSet(insertionCursor)
        code.end()

        isPair(previous, unit)
        code.openIf()
        code.localGet(written)
        code.i64Const(3)
        code.op(WasmOpcode.i64Sub)
        code.localSet(written)
        code.localGet(previous)
        code.i64Const(0xD800)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(10)
        code.op(WasmOpcode.i64Shl)
        code.localGet(unit)
        code.op(WasmOpcode.i64Add)
        code.i64Const(0x10000 - 0xDC00)
        code.op(WasmOpcode.i64Add)
        code.localSet(scratch)
        emitFourByteUTF8Scalar(&code, buffer: buffer, byteOffset: written, scalar: scratch)
        code.i64Const(4)
        code.localSet(width)
        code.elseBranch()
        code.localGet(buffer)
        code.localGet(written)
        code.op(WasmOpcode.i64Add)
        code.localSet(scratch)
        emitCharToUtf8(&code, charLocal: unit, bufLocal: scratch, lenLocal: width)
        code.end()
        code.localGet(written)
        code.localGet(width)
        code.op(WasmOpcode.i64Add)
        code.localSet(written)
        code.localGet(unit)
        code.localSet(previous)
        code.br(0)
        code.end()
        code.end()
        emitStoreStringLayout(&code, dataLocal: buffer, charLenLocal: units, byteLenLocal: bytes, scratchLocal: object)
    }

    static func emitStringReplaceBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int,
        charNeedles: Bool = false
    ) {
        let b = argumentCount
        let sd = b, sl = b + 1, od = b + 2, ol = b + 3
        let nd = b + 4, nl = b + 5, buf = b + 6, i = b + 7, w = b + 8
        let cnt = b + 9, j = b + 10, a = b + 11, nb = b + 12, resLen = b + 13, cl = b + 14
        emitLoadStringBytes(&code, string: 0, data: sd, length: sl)
        if charNeedles {
            code.i64Const(4)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(od)
            emitCharToUtf8(&code, charLocal: 1, bufLocal: od, lenLocal: ol)
            code.i64Const(4)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(nd)
            emitCharToUtf8(&code, charLocal: 2, bufLocal: nd, lenLocal: nl)
        } else {
            emitLoadStringBytes(&code, string: 1, data: od, length: ol)
            emitLoadStringBytes(&code, string: 2, data: nd, length: nl)
            code.localGet(ol)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitEmptyNeedleReplace(&code, ctx: ctx, argumentCount: argumentCount)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(0)
        code.localSet(cnt)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(sl)
        code.localGet(ol)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.brIf(1)
        emitReplaceMatchAt(&code, sd: sd, od: od, ol: ol, i: i, j: j, a: a, b: nb, icParam: 3)
        code.openIf()
        code.increment(cnt)
        code.localGet(i)
        code.localGet(ol)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.elseBranch()
        code.increment(i)
        code.end()
        code.br(0)
        code.end()
        code.end()
        code.localGet(sl)
        code.localGet(cnt)
        code.localGet(nl)
        code.localGet(ol)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localSet(resLen)
        code.localGet(resLen)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localSet(i)
        code.i64Const(0)
        code.localSet(w)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(sl)
        code.localGet(ol)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.brIf(1)
        emitReplaceMatchAt(&code, sd: sd, od: od, ol: ol, i: i, j: j, a: a, b: nb, icParam: 3)
        code.openIf()
        code.i64Const(0)
        code.localSet(j)
        code.beginCountedLoop(index: j, limit: nl, unsigned: true)
        emitByteAt(&code, dataLocal: nd, indexLocal: j)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: w, valueLocal: a)
        code.increment(w)
        code.endCountedLoop(index: j)
        code.localGet(i)
        code.localGet(ol)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.elseBranch()
        emitByteAt(&code, dataLocal: sd, indexLocal: i)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: w, valueLocal: a)
        code.increment(w)
        code.increment(i)
        code.end()
        code.br(0)
        code.end()
        code.end()
        code.beginCountedLoop(index: i, limit: sl, unsigned: true)
        emitByteAt(&code, dataLocal: sd, indexLocal: i)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: w, valueLocal: a)
        code.increment(w)
        code.endCountedLoop(index: i)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 8)
        code.localGet(cnt)
        if charNeedles {
            emitCharUTF16Width(&code, local: 2)
            emitCharUTF16Width(&code, local: 1)
            code.op(WasmOpcode.i64Sub)
        } else {
            emitLoadAt(&code, baseLocal: 2, byteOffset: 8)
            emitLoadAt(&code, baseLocal: 1, byteOffset: 8)
            code.op(WasmOpcode.i64Sub)
        }
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localSet(cl)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: cl, byteLenLocal: resLen, scratchLocal: i)
    }

    // Byte matching cannot see either UTF-16 half of a supplementary scalar,
    // and inserting a surrogate may change the canonical WTF-8 seam.
    // Ordinary Char replacements keep the existing byte-copy path.
    static func emitStringReplaceFirstSurrogatePath(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        for local in [1, 2] {
            code.localGet(local)
            code.i64Const(0xD800)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(0x7FF)
            code.op(WasmOpcode.i64LeU)
            if local == 2 { code.op(WasmOpcode.i32Or) }
        }
        code.openIf()
        emitStringReplaceFirstLogicalBody(&code, ctx: ctx, argumentCount: argumentCount, charNeedles: true)
        code.end()
    }

    private static func emitStringReplaceFirstLogicalBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int, charNeedles: Bool
    ) {
        let index = argumentCount
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        code.localGet(3)
        emitHelperCall(&code, ctx: ctx,
                       charNeedles ? "__kk_wasm_string_index_of_char" : "__kk_wasm_string_index_of", 4)
        code.localTee(index)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(0)
        code.i64Const(0)
        code.localGet(index)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring_to", 3)
        code.localGet(2)
        if charNeedles {
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
        }
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(0)
        code.localGet(index)
        if charNeedles {
            code.i64Const(1)
        } else {
            emitStringLogicalLength(&code, ctx: ctx, stringLocal: 1)
        }
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.op(WasmOpcode.return)
    }

    static func emitStringReplaceFirstBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        charNeedles: Bool
    ) {
        let b = argumentCount
        let sd = b, sl = b + 1, od = b + 2, ol = b + 3, nd = b + 4, nl = b + 5
        let idx = b + 6, buf = b + 7, i = b + 8, j = b + 9, w = b + 10
        let resLen = b + 11, cl = b + 12, a = b + 13
        // Case-insensitive String matching uses logical UTF-16 indices and
        // Unicode folding; the byte-copy path only folds ASCII bytes.
        if !charNeedles {
            code.localGet(3)
            code.i64Truthy()
            code.openIf()
            emitStringReplaceFirstLogicalBody(&code, ctx: ctx, argumentCount: argumentCount, charNeedles: false)
            code.end()
        }
        emitLoadStringBytes(&code, string: 0, data: sd, length: sl)
        if charNeedles {
            code.i64Const(4)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(od)
            emitCharToUtf8(&code, charLocal: 1, bufLocal: od, lenLocal: ol)
            code.i64Const(4)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.localSet(nd)
            emitCharToUtf8(&code, charLocal: 2, bufLocal: nd, lenLocal: nl)
        } else {
            emitLoadStringBytes(&code, string: 1, data: od, length: ol)
            emitLoadStringBytes(&code, string: 2, data: nd, length: nl)
        }
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        code.localGet(3)
        code.call(ctx.emittedHelperIndex(
            for: charNeedles ? "$__kk_wasm_string_index_of_bytes_char" : "$__kk_wasm_string_index_of_bytes",
            argumentCount: 4
        ))
        code.localSet(idx)
        code.localGet(idx)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(sl)
        code.localGet(ol)
        code.op(WasmOpcode.i64Sub)
        code.localGet(nl)
        code.op(WasmOpcode.i64Add)
        code.localSet(resLen)
        code.localGet(resLen)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localSet(i)
        code.beginCountedLoop(index: i, limit: idx, unsigned: true)
        emitByteAt(&code, dataLocal: sd, indexLocal: i)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: i, valueLocal: a)
        code.endCountedLoop(index: i)
        code.localGet(idx)
        code.localSet(w)
        code.i64Const(0)
        code.localSet(j)
        code.beginCountedLoop(index: j, limit: nl, unsigned: true)
        emitByteAt(&code, dataLocal: nd, indexLocal: j)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: w, valueLocal: a)
        code.increment(w)
        code.endCountedLoop(index: j)
        code.localGet(idx)
        code.localGet(ol)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.beginCountedLoop(index: i, limit: sl, unsigned: true)
        emitByteAt(&code, dataLocal: sd, indexLocal: i)
        code.localSet(a)
        emitByteStore(&code, bufLocal: buf, indexLocal: w, valueLocal: a)
        code.increment(w)
        code.endCountedLoop(index: i)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 8)
        if charNeedles {
            emitCharUTF16Width(&code, local: 1)
            code.op(WasmOpcode.i64Sub)
            emitCharUTF16Width(&code, local: 2)
            code.op(WasmOpcode.i64Add)
        } else {
            emitLoadAt(&code, baseLocal: 1, byteOffset: 8)
            code.op(WasmOpcode.i64Sub)
            emitLoadAt(&code, baseLocal: 2, byteOffset: 8)
            code.op(WasmOpcode.i64Add)
        }
        code.localSet(cl)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: cl, byteLenLocal: resLen, scratchLocal: i)
    }

    static func emitStringSplitBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let b = argumentCount
        let sd = b, sl = b + 1, dd = b + 2, dl = b + 3
        let list = b + 4, i = b + 5, seg = b + 6, j = b + 7, a = b + 8
        emitLoadStringBytes(&code, string: 0, data: sd, length: sl)
        emitLoadStringBytes(&code, string: 1, data: dd, length: dl)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_array_list_of", 2)
        code.localSet(list)
        code.i64Const(0)
        code.localSet(i)
        code.i64Const(0)
        code.localSet(seg)
        code.localGet(dl)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // The two-argument contract splits at every UTF-16 boundary,
        // including before the first and after the last code unit.
        if argumentCount == 2 || argumentCount == 4 {
            if argumentCount == 4 {
                // A one-field split never examines the delimiter or input.
                code.localGet(3)
                code.i64Const(1)
                code.op(WasmOpcode.i64Eq)
                code.openIf()
                code.localGet(list)
                code.localGet(0)
                emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
                code.op(WasmOpcode.drop)
                code.localGet(list)
                code.op(WasmOpcode.return)
                code.end()
            }
            func appendEmpty() {
                // Empty slices are valid at the start of every String.
                code.localGet(list)
                code.localGet(0)
                code.i64Const(0)
                code.i64Const(0)
                emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
                emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
                code.op(WasmOpcode.drop)
            }
            appendEmpty()
            code.openBlock()
            code.openLoop()
            if argumentCount == 4 {
                code.localGet(3)
                code.i64Const(0)
                code.op(WasmOpcode.i64GtS)
                code.openIf()
                emitLoadAt(&code, baseLocal: list, byteOffset: L.listCountOffset)
                code.localGet(3)
                code.i64Const(1)
                code.op(WasmOpcode.i64Sub)
                code.op(WasmOpcode.i64Eq)
                code.openIf()
                // seg counts logical UTF-16 units, not packed byte cursors.
                code.localGet(list)
                code.localGet(0)
                code.localGet(seg)
                emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring", 2)
                emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
                code.op(WasmOpcode.drop)
                code.localGet(list)
                code.op(WasmOpcode.return)
                code.end()
                code.end()
            }
            code.localGet(0)
            code.localGet(i)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
            code.localTee(a)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.brIf(1)
            code.localGet(list)
            code.localGet(a)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_char_to_string", 1)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(a)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.localSet(i)
            if argumentCount == 4 {
                code.localGet(seg)
                code.i64Const(1)
                code.op(WasmOpcode.i64Add)
                code.localSet(seg)
            }
            code.br(0)
            code.end()
            code.end()
            appendEmpty()
        } else {
            code.beginCountedLoop(index: i, limit: sl, unsigned: true)
            code.localGet(0)
            code.localGet(i)
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
            code.localSet(a)
            code.localGet(list)
            code.localGet(a)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.endCountedLoop(index: i)
        }
        code.localGet(list)
        code.op(WasmOpcode.return)
        code.end()
        if argumentCount == 4 {
            code.localGet(2)
            code.i64Truthy()
            code.openIf()
            code.localGet(3)
            code.i64Const(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(list)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(list)
            code.op(WasmOpcode.return)
            code.end()
            // Nonempty, case-insensitive delimiters use logical UTF-16
            // indices and the shared Unicode String-needle matcher. Slices
            // come from the original String, not a folded copy.
            emitStringLogicalLength(&code, ctx: ctx, stringLocal: 1)
            code.localSet(dl)
            code.openBlock()
            code.openLoop()
            code.localGet(3)
            code.i64Const(0)
            code.op(WasmOpcode.i64GtS)
            code.openIf()
            emitLoadAt(&code, baseLocal: list, byteOffset: L.listCountOffset)
            code.localGet(3)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i64Eq)
            code.brIf(2)
            code.end()
            for local in [0, 1, seg, 2] { code.localGet(local) }
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_index_of", 4)
            code.localTee(i)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.brIf(1)
            code.localGet(list)
            for local in [0, seg, i] { code.localGet(local) }
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring_to", 3)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(i)
            code.localGet(dl)
            code.op(WasmOpcode.i64Add)
            code.localSet(seg)
            code.br(0)
            code.end()
            code.end()
            code.localGet(list)
            code.localGet(0)
            code.localGet(seg)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_substring", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(list)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.openBlock()
        code.openLoop()
        // Preserve the exact-match, nonempty-delimiter path.
        if argumentCount == 4 {
            code.localGet(2)
            code.op(WasmOpcode.i64Eqz)
            code.localGet(3)
            code.i64Const(0)
            code.op(WasmOpcode.i64GtS)
            code.op(WasmOpcode.i32And)
            code.openIf()
            emitLoadAt(&code, baseLocal: list, byteOffset: L.listCountOffset)
            code.localGet(3)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i64Eq)
            // Leave the outer scan block; its final slice appends the suffix.
            code.brIf(2)
            code.end()
        }
        code.localGet(i)
        code.localGet(sl)
        code.localGet(dl)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.brIf(1)
        code.i64Const(0)
        code.localSet(j)
        code.openBlock()
        code.openLoop()
        code.localGet(j)
        code.localGet(dl)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.localGet(0)
        code.localGet(seg)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
        code.localSet(a)
        code.localGet(list)
        code.localGet(a)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
        code.op(WasmOpcode.drop)
        code.localGet(i)
        code.localGet(dl)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.localGet(i)
        code.localSet(seg)
        code.br(3)
        code.end()
        code.localGet(i)
        code.localGet(j)
        code.op(WasmOpcode.i64Add)
        code.localSet(a)
        emitByteAt(&code, dataLocal: sd, indexLocal: a)
        code.localSet(a)
        emitByteAt(&code, dataLocal: dd, indexLocal: j)
        code.localGet(a)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.br(2)
        code.end()
        code.endCountedLoop(index: j)
        code.endCountedLoop(index: i)
        code.localGet(0)
        code.localGet(seg)
        code.localGet(sl)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_slice_bytes", 3)
        code.localSet(a)
        code.localGet(list)
        code.localGet(a)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
        code.op(WasmOpcode.drop)
        code.localGet(list)
    }

    /// Kotlin Char.isWhitespace over a decoded WTF-8 scalar. Supplementary
    /// scalars consist of two non-whitespace UTF-16 Char units.
    private static func emitScalarIsKotlinWhitespace(
        _ code: inout WasmCode, ctx: WasmModuleContext, scalar: Int
    ) {
        code.localGet(scalar)
        code.i64Const(0x7F)
        code.op(WasmOpcode.i64LeU)
        code.openIf(result: .i32)
        // The ASCII part of Char.isWhitespace: space, 09..0D, 1C..1F.
        code.localGet(scalar)
        code.i64Const(0x20)
        code.op(WasmOpcode.i64Eq)
        code.localGet(scalar)
        code.i64Const(0x09)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(4)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32Or)
        code.localGet(scalar)
        code.i64Const(0x1C)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(3)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32Or)
        code.elseBranch()
        code.localGet(scalar)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64LeU)
        code.openIf(result: .i32)
        // The same shared Unicode general-category table as Char.isWhitespace.
        code.localGet(scalar)
        emitHelperCall(&code, ctx: ctx, "__kk_char_unicode_category", 1)
        code.i64Const(12) // SPACE_SEPARATOR
        code.op(WasmOpcode.i64Sub)
        code.i64Const(2) // through PARAGRAPH_SEPARATOR
        code.op(WasmOpcode.i64LeU)
        code.elseBranch()
        code.i32Const(0)
        code.end()
        code.end()
    }

    static func emitStringIsEmptyOrBlankBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, blank: Bool, negate: Bool, argumentCount: Int
    ) {
        let data = argumentCount, len = argumentCount + 1, i = argumentCount + 2
        let record = argumentCount + 3, scalar = argumentCount + 4
        if !blank {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        } else {
            emitLoadStringBytes(&code, string: 0, data: data, length: len)
            code.i64Const(0)
            code.localSet(i)
            code.openBlock(result: .i64)
            code.openLoop()
            code.localGet(i)
            code.localGet(len)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            code.i64Const(1)
            code.br(2)
            code.end()
            // WTF-8 preserves unpaired Kotlin Char surrogates. A valid
            // supplementary scalar consists of two non-whitespace Char units.
            code.localGet(data)
            code.localGet(len)
            code.localGet(i)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
            code.localTee(record)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(0)
            code.br(2)
            code.end()
            code.localGet(record)
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
            code.localSet(scalar)
            emitScalarIsKotlinWhitespace(&code, ctx: ctx, scalar: scalar)
            code.op(WasmOpcode.i32Eqz)
            code.openIf()
            code.i64Const(0)
            code.br(2)
            code.end()
            code.localGet(i)
            code.localGet(record)
            code.i64Const(32)
            code.op(WasmOpcode.i64ShrU)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
            code.br(0)
            code.end()
            // Dead push: the loop never falls through, but the validator
            // still expects the i64 block result after `end`.
            code.i64Const(0)
            code.end()
        }
        if negate {
            code.i64Const(1)
            code.op(WasmOpcode.i64Xor)
        }
    }

    static func emitStringReversedBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int
    ) {
        let data = argumentCount, len = data + 1, buf = data + 2
        let read = data + 3, write = data + 4, record = data + 5, width = data + 6
        let low = data + 7, high = data + 8, scalar = data + 9
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localTee(len)
        code.localSet(write)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.beginCountedLoop(index: read, limit: len, unsigned: true)
        code.localGet(data)
        code.localGet(len)
        code.localGet(read)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.localSet(record)

        // An existing pair is one four-byte record and stays together. An
        // input low/high pair becomes adjacent high/low on reversal.
        code.openBlock()
        code.localGet(record)
        code.i64Const((3 << 32) | 0xDC00)
        code.op(WasmOpcode.i64Sub)
        code.localTee(low)
        code.i64Const(0x3FF)
        code.op(WasmOpcode.i64GtU)
        code.brIf(0)
        code.localGet(data)
        code.localGet(len)
        code.localGet(read)
        code.i64Const(3)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.i64Const((3 << 32) | 0xD800)
        code.op(WasmOpcode.i64Sub)
        code.localTee(high)
        code.i64Const(0x3FF)
        code.op(WasmOpcode.i64GtU)
        code.brIf(0)
        code.localGet(high)
        code.i64Const(10)
        code.op(WasmOpcode.i64Shl)
        code.localGet(low)
        code.op(WasmOpcode.i64Add)
        code.i64Const(0x1_0000)
        code.op(WasmOpcode.i64Add)
        code.localSet(scalar)
        code.localGet(write)
        code.i64Const(4)
        code.op(WasmOpcode.i64Sub)
        code.localSet(write)
        emitFourByteUTF8Scalar(&code, buffer: buf, byteOffset: write, scalar: scalar)
        code.localGet(read)
        code.i64Const(6)
        code.op(WasmOpcode.i64Add)
        code.localSet(read)
        code.br(1)
        code.end()

        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.localTee(width)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // A byte from an older malformed producer has no scalar record.
        code.i64Const(1)
        code.localSet(width)
        code.end()
        code.localGet(write)
        code.localGet(width)
        code.op(WasmOpcode.i64Sub)
        code.localSet(write)
        for (pointer, offset) in [(buf, write), (data, read)] {
            code.localGet(pointer)
            code.localGet(offset)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
        }
        code.localGet(width)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.localGet(read)
        code.localGet(width)
        code.op(WasmOpcode.i64Add)
        code.localSet(read)
        code.br(0)
        code.end()
        code.end()
        code.localGet(buf)
        code.localGet(write)
        code.op(WasmOpcode.i64Add)
        code.localSet(buf)
        code.localGet(len)
        code.localGet(write)
        code.op(WasmOpcode.i64Sub)
        code.localSet(len)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: len, byteLenLocal: len, scratchLocal: data)
    }

    // The Native Char bridges also use Swift UnicodeScalar.Properties. Emit
    // one shared lookup per guest module, including derived Uppercase and
    // Lowercase properties (not just the general-category letter classes).
    // Deduplicate 256-code-point pages across the whole Unicode range so an
    // ordinary Char predicate does not embed a megabyte-sized raw table.
    private static let unicodeCharPageCount = 0x1100
    private static let unicodeCharPropertyData: [UInt8] = {
        let categories: [Unicode.GeneralCategory] = [
            .unassigned, .uppercaseLetter, .lowercaseLetter, .titlecaseLetter,
            .modifierLetter, .otherLetter, .nonspacingMark, .enclosingMark,
            .spacingMark, .decimalNumber, .letterNumber, .otherNumber,
            .spaceSeparator, .lineSeparator, .paragraphSeparator, .control,
            .format, .privateUse, .surrogate, .dashPunctuation, .openPunctuation,
            .closePunctuation, .connectorPunctuation, .otherPunctuation,
            .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol,
            .initialPunctuation, .finalPunctuation,
        ]
        let ordinal = Dictionary(uniqueKeysWithValues: categories.enumerated().map { ($1, UInt8($0)) })
        var indices: [UInt8] = []
        var pages: [UInt8] = []
        var pageIndices: [[UInt8]: UInt16] = [:]
        for pageNumber in 0..<unicodeCharPageCount {
            let page = (0..<256).map { low -> UInt8 in
                let value = pageNumber * 256 + low
                // Kotlin Char is a UTF-16 code unit, including surrogates.
                if (0xD800...0xDFFF).contains(value) { return 18 }
                guard let scalar = UnicodeScalar(value) else { return 0 }
                let properties = scalar.properties
                return (ordinal[properties.generalCategory] ?? 0)
                    | (properties.isUppercase ? 0x20 : 0)
                    | (properties.isLowercase ? 0x40 : 0)
            }
            let index: UInt16
            if let existing = pageIndices[page] {
                index = existing
            } else {
                index = UInt16(pageIndices.count)
                pageIndices[page] = index
                pages.append(contentsOf: page)
            }
            indices.append(UInt8(truncatingIfNeeded: index))
            indices.append(UInt8(index >> 8))
        }
        return indices + pages
    }()

    static func emitUnicodeCharPropertyBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        let offset: Int64
        if let existing = ctx.unicodeCharPropertiesOffset {
            offset = existing
        } else {
            offset = ctx.dataOffset(for: unicodeCharPropertyData)
            ctx.unicodeCharPropertiesOffset = offset
        }
        // Reject invalid scalar values before indexing, including negative Ints.
        code.localGet(0)
        code.i64Const(0x10FFFF)
        code.op(WasmOpcode.i64LeU)
        code.openIf(result: .i64)
        code.i64Const(offset)
        code.localGet(0)
        code.i64Const(8)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load16U()
        code.op(WasmOpcode.i64ExtendI32U)
        code.i64Const(8)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(offset + Int64(unicodeCharPageCount * 2))
        code.op(WasmOpcode.i64Add)
        code.localGet(0)
        code.i64Const(255)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Load8U()
        code.op(WasmOpcode.i64ExtendI32U)
        let mask: Int64 = name == "__kk_char_unicode_category" ? 0x1F
            : name == "__kk_char_is_uppercase" ? 0x20 : 0x40
        code.i64Const(mask)
        code.op(WasmOpcode.i64And)
        if mask != 0x1F {
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.i64ExtendFromComparison()
        }
        code.elseBranch()
        code.i64Const(0)
        code.end()
    }

    private struct CharDigitSpan {
        let lower: Int64
        var upper: Int64
        let firstDigit: Int64
    }

    private static let asciiCharDigits = [
        CharDigitSpan(lower: 0x30, upper: 0x39, firstDigit: 0),
        CharDigitSpan(lower: 0x41, upper: 0x5A, firstDigit: 10),
        CharDigitSpan(lower: 0x61, upper: 0x7A, firstDigit: 10),
    ]

    private static let nonASCIICharDigits: [CharDigitSpan] = {
        var spans: [CharDigitSpan] = []
        let decimalDigits = CharacterSet.decimalDigits
        for scalarValue in 0x80...0x10FFFF {
            guard let scalar = UnicodeScalar(scalarValue), decimalDigits.contains(scalar),
                  let numericValue = scalar.properties.numericValue,
                  numericValue >= 0, numericValue <= 9, numericValue == numericValue.rounded()
            else { continue }
            let code = Int64(scalarValue)
            let digit = Int64(numericValue)
            if let last = spans.last, last.upper + 1 == code, last.firstDigit + code - last.lower == digit {
                spans[spans.count - 1].upper = code
            } else {
                spans.append(CharDigitSpan(lower: code, upper: code, firstDigit: digit))
            }
        }
        spans.append(CharDigitSpan(lower: 0xFF21, upper: 0xFF3A, firstDigit: 10))
        spans.append(CharDigitSpan(lower: 0xFF41, upper: 0xFF5A, firstDigit: 10))
        return spans.sorted { $0.lower < $1.lower }
    }()

    static func emitCharDigitValueBody(_ code: inout WasmCode) {
        func emitSearch(_ code: inout WasmCode, _ spans: ArraySlice<CharDigitSpan>) {
            guard !spans.isEmpty else {
                code.i64Const(-1)
                return
            }
            let mid = spans.startIndex + spans.count / 2
            let span = spans[mid]
            code.localGet(0)
            code.i64Const(span.lower)
            code.op(WasmOpcode.i64LtU)
            code.openIf(result: .i64)
            emitSearch(&code, spans[..<mid])
            code.elseBranch()
            code.localGet(0)
            code.i64Const(span.upper)
            code.op(WasmOpcode.i64LeU)
            code.openIf(result: .i64)
            code.localGet(0)
            code.i64Const(span.lower - span.firstDigit)
            code.op(WasmOpcode.i64Sub)
            code.elseBranch()
            emitSearch(&code, spans[(mid + 1)...])
            code.end()
            code.end()
        }

        code.localGet(0)
        code.i64Const(0x80)
        code.op(WasmOpcode.i64LtU)
        code.openIf(result: .i64)
        emitSearch(&code, asciiCharDigits[...])
        code.elseBranch()
        emitSearch(&code, nonASCIICharDigits[...])
        code.end()
    }

    static func emitCharCaseBody(_ code: inout WasmCode, upper: Bool) {
        code.localGet(0)
        code.i64Const(upper ? 97 : 65)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.i64Const(upper ? 122 : 90)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.localGet(0)
        code.i64Const(32)
        code.op(upper ? WasmOpcode.i64Sub : WasmOpcode.i64Add)
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

    static func emitCharToStringCaseBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int, upper: Bool
    ) {
        let c = argumentCount, buf = argumentCount + 1
        let len = argumentCount + 2, cl = argumentCount + 3, obj = argumentCount + 4
        emitCharCaseBody(&code, upper: upper)
        code.localSet(c)
        code.i64Const(4)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        emitCharToUtf8(&code, charLocal: c, bufLocal: buf, lenLocal: len)
        code.i64Const(1)
        code.localSet(cl)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: cl, byteLenLocal: len, scratchLocal: obj)
    }

    static func emitStringCapitalizeBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int, upper: Bool
    ) {
        let data = argumentCount, len = argumentCount + 1, buf = argumentCount + 2
        let i = argumentCount + 3, c = argumentCount + 4, cl = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(len)
        code.localGet(len)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(data)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 8)
        code.localSet(cl)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(buf)
        code.i64Const(0)
        code.localSet(i)
        code.beginCountedLoop(index: i, limit: len, unsigned: true)
        emitByteAt(&code, dataLocal: data, indexLocal: i)
        code.localSet(c)
        code.localGet(i)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitAsciiCase(&code, local: c, upper: upper)
        code.end()
        emitByteStore(&code, bufLocal: buf, indexLocal: i, valueLocal: c)
        code.endCountedLoop(index: i)
        emitWrapString(&code, ctx: ctx, dataLocal: buf, charLenLocal: cl, byteLenLocal: len, scratchLocal: c)
    }

    private static func emitReplaceMatchAt(
        _ code: inout WasmCode,
        sd: Int, od: Int, ol: Int, i: Int, j: Int, a: Int, b: Int, icParam: Int
    ) {
        code.i64Const(0)
        code.localSet(j)
        code.openBlock(result: .i64)
        code.openLoop()
        code.localGet(j)
        code.localGet(ol)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        code.i64Const(1)
        code.br(2)
        code.end()
        code.localGet(i)
        code.localGet(j)
        code.op(WasmOpcode.i64Add)
        code.localSet(a)
        emitByteAt(&code, dataLocal: sd, indexLocal: a)
        code.localSet(a)
        emitByteAt(&code, dataLocal: od, indexLocal: j)
        code.localSet(b)
        code.localGet(icParam)
        code.i64Truthy()
        code.openIf()
        emitAsciiCase(&code, local: a)
        emitAsciiCase(&code, local: b)
        code.end()
        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.br(2)
        code.end()
        code.increment(j)
        code.br(0)
        code.end()
        // The loop never falls through (every path branches out), but the
        // validator still treats the position after `end` as reachable —
        // satisfy the block's i64 result with a dead constant.
        code.i64Const(0)
        code.end()
        code.i64Truthy()
    }
}
