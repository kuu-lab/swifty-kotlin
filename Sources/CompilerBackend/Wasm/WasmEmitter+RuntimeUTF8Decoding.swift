import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    /// ByteArray.decodeToString(startIndex, endIndex, throwOnInvalidSequence).
    /// Decode the JDK's maximal accepted UTF-8 prefix: malformed surrogate
    /// encodings consume the full sequence, while invalid restricted
    /// continuation bytes start a new sequence. Count first for exact storage.
    static func emitByteArrayDecodeUTF8RangeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let size = 4, index = 5, first = 6, width = 7, consumed = 8
        let next = 9, valid = 10, second = 11, byteCount = 12
        let string = 13, buffer = 14, written = 15, offset = 16

        // The public source bridge passes a primitive ByteArray carrier.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ByteArray"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localSet(size)

        func appendInt(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        }
        func appendText(_ code: inout WasmCode, _ text: String) {
            emitLiteralString(&code, ctx: ctx, text)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        }
        func throwEmpty(_ code: inout WasmCode, ctor: String) {
            emitHelperCall(&code, ctx: ctx, ctor, 1)
            code.globalSet(ctx.thrownGlobal)
            emitLiteralString(&code, ctx: ctx, "")
            code.op(WasmOpcode.return)
        }

        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(2)
        code.localGet(size)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "startIndex=")
        appendInt(&code, 1)
        appendText(&code, ", endIndex=")
        appendInt(&code, 2)
        appendText(&code, ", size=")
        appendInt(&code, size)
        throwEmpty(&code, ctor: "__kk_index_out_of_bounds_exception_new_message")
        code.end()

        func loadByte(_ code: inout WasmCode, relativeOffset: Int?) {
            code.localGet(0)
            code.localGet(index)
            if let relativeOffset {
                code.localGet(relativeOffset)
                code.op(WasmOpcode.i64Add)
            }
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.i64Load(offset: 0)
            code.i64Const(255)
            code.op(WasmOpcode.i64And)
        }
        func nextSequence(_ code: inout WasmCode) {
            loadByte(&code, relativeOffset: nil)
            code.localSet(first)
            code.i64Const(0)
            code.localSet(width)
            for (lower, upper, bytes): (Int64, Int64, Int64) in [
                (0, 0x7F, 1), (0xC2, 0xDF, 2), (0xE0, 0xEF, 3), (0xF0, 0xF4, 4),
            ] {
                code.localGet(first)
                code.i64Const(lower)
                code.op(WasmOpcode.i64GeU)
                code.localGet(first)
                code.i64Const(upper)
                code.op(WasmOpcode.i64LeU)
                code.op(WasmOpcode.i32And)
                code.openIf()
                code.i64Const(bytes)
                code.localSet(width)
                code.end()
            }
            code.i64Const(1)
            code.localSet(consumed)
            code.localGet(width)
            code.i64Truthy()
            code.i64ExtendFromComparison()
            code.localSet(valid)
            code.i64Const(0)
            code.localSet(second)
            code.openBlock()
            code.openLoop()
            code.localGet(consumed)
            code.localGet(width)
            code.op(WasmOpcode.i64GeU)
            code.brIf(1)
            code.localGet(index)
            code.localGet(consumed)
            code.op(WasmOpcode.i64Add)
            code.localGet(2)
            code.op(WasmOpcode.i64GeS)
            code.openIf()
            code.i64Const(0)
            code.localSet(valid)
            code.br(2)
            code.end()
            loadByte(&code, relativeOffset: consumed)
            code.localTee(next)
            code.i64Const(0xC0)
            code.op(WasmOpcode.i64And)
            code.i64Const(0x80)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.i64Const(0)
            code.localSet(valid)
            code.br(2)
            code.end()
            code.localGet(consumed)
            code.i64Const(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(next)
            code.localSet(second)
            for (lead, bound, comparison): (Int64, Int64, UInt8) in [
                (0xE0, 0xA0, WasmOpcode.i64LtU),
                (0xF0, 0x90, WasmOpcode.i64LtU),
                (0xF4, 0x8F, WasmOpcode.i64GtU),
            ] {
                code.localGet(first)
                code.i64Const(lead)
                code.op(WasmOpcode.i64Eq)
                code.localGet(next)
                code.i64Const(bound)
                code.op(comparison)
                code.op(WasmOpcode.i32And)
                code.openIf()
                code.i64Const(0)
                code.localSet(valid)
                code.br(3)
                code.end()
            }
            code.end()
            code.localGet(consumed)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(consumed)
            code.br(0)
            code.end()
            code.end()
            // The JDK consumes the complete ED A0..BF xx surrogate
            // encoding as one invalid sequence, unlike WTF-8 storage.
            code.localGet(first)
            code.i64Const(0xED)
            code.op(WasmOpcode.i64Eq)
            code.localGet(second)
            code.i64Const(0xA0)
            code.op(WasmOpcode.i64GeU)
            code.op(WasmOpcode.i32And)
            code.openIf()
            code.i64Const(0)
            code.localSet(valid)
            code.end()
        }
        func startPass(_ code: inout WasmCode) {
            code.localGet(1)
            code.localSet(index)
            code.openBlock()
            code.openLoop()
            code.localGet(index)
            code.localGet(2)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            nextSequence(&code)
        }
        func finishPass(_ code: inout WasmCode) {
            code.localGet(index)
            code.localGet(consumed)
            code.op(WasmOpcode.i64Add)
            code.localSet(index)
            code.br(0)
            code.end()
            code.end()
        }

        startPass(&code)
        code.localGet(valid)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(3)
        code.i64Truthy()
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Input length = ")
        appendInt(&code, consumed)
        throwEmpty(&code, ctor: "$__kk_wasm_malformed_input_exception_new_message")
        code.end()
        code.localGet(byteCount)
        code.localGet(valid)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.localGet(consumed)
        code.elseBranch()
        code.i64Const(3)
        code.end()
        code.op(WasmOpcode.i64Add)
        code.localSet(byteCount)
        finishPass(&code)

        // Allocate the small String header first, then reserve a checked
        // word buffer large enough for its exact packed byte payload. The
        // checked allocator cannot wrap a near-wasm32-limit request; its
        // storage is private to this immutable String.
        code.i64Const(32)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(string)
        code.localGet(byteCount)
        code.i64Const(7)
        code.op(WasmOpcode.i64Add)
        code.i64Const(3)
        code.op(WasmOpcode.i64ShrU)
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_out_of_memory_error_new", 0)
        code.globalSet(ctx.thrownGlobal)
        emitLiteralString(&code, ctx: ctx, "")
        code.op(WasmOpcode.return)
        code.end()
        emitStoreAtConst(&code, baseLocal: string, byteOffset: L.typeIDOffset, value: L.stringTypeID)
        emitStoreAtConst(&code, baseLocal: string, byteOffset: L.stringUTF16CacheOffset, value: 0)
        emitStoreAt(&code, baseLocal: string, byteOffset: 0, valueLocal: buffer)
        emitStoreAt(&code, baseLocal: string, byteOffset: 8, valueLocal: byteCount)
        emitStoreAt(&code, baseLocal: string, byteOffset: 16, valueLocal: byteCount)

        func writeByte(_ code: inout WasmCode, value: (inout WasmCode) -> Void) {
            code.localGet(buffer)
            code.localGet(written)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            value(&code)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Store8()
            code.localGet(written)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(written)
        }
        startPass(&code)
        code.localGet(valid)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.localSet(offset)
        code.openBlock()
        code.openLoop()
        code.localGet(offset)
        code.localGet(consumed)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        writeByte(&code) { loadByte(&$0, relativeOffset: offset) }
        code.localGet(offset)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(offset)
        code.br(0)
        code.end()
        code.end()
        code.elseBranch()
        for replacement: Int64 in [0xEF, 0xBF, 0xBD] {
            writeByte(&code) { $0.i64Const(replacement) }
        }
        code.end()
        finishPass(&code)
        code.localGet(string)
    }
}
