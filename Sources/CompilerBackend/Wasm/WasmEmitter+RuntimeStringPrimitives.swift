import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    /// `ptr, len -> i64`: flat String {data, length, byteCount, hash} with the
    /// string type tag in the header slot.
    static func emitStringLiteralBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitWrapString(&code, ctx: ctx, dataLocal: 0, charLenLocal: 1, byteLenLocal: 1, scratchLocal: 2)
    }

    /// Module-local canonical String identities. Hash UTF-16 units rather
    /// than raw WTF-8 bytes, so equality agrees with String.compareTo even
    /// when a surrogate pair has a different internal byte representation.
    /// Buckets are allocated on first use; the bump allocator keeps the
    /// interned immutable strings alive for this module's lifetime.
    static func emitStringInternBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, poolGlobal: Int
    ) {
        let cursor = 1, record = 2, hash = 3, buckets = 4, bucket = 5
        let node = 6, candidate = 7, newNode = 8
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.i64Const(Int64(bitPattern: 0xCBF29CE484222325))
        code.localSet(hash)
        code.localGet(0)
        code.i64Const(-1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.openBlock()
        code.openLoop()
        code.localGet(0)
        code.localGet(cursor)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_step", 2)
        code.localTee(record)
        code.i64Const(-1)
        code.op(WasmOpcode.i64Eq)
        code.brIf(1)
        code.localGet(hash)
        code.localGet(record)
        code.i64Const(0xFFFF)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Xor)
        code.i64Const(0x100000001B3)
        code.op(WasmOpcode.i64Mul)
        code.localSet(hash)
        code.localGet(record)
        code.i64Const(16)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(cursor)
        code.br(0)
        code.end()
        code.end()
        code.globalGet(poolGlobal)
        code.localTee(buckets)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(256 * 8)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localTee(buckets)
        code.globalSet(poolGlobal)
        code.end()
        // 256 chains; each node is {next, hash, canonical String}. Compare
        // the complete UTF-16 string on a hash collision, never hash alone.
        code.localGet(buckets)
        code.localGet(hash)
        code.i64Const(255)
        code.op(WasmOpcode.i64And)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localTee(bucket)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 0)
        code.localSet(node)
        code.openBlock()
        code.openLoop()
        code.localGet(node)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: node, byteOffset: 8)
        code.localGet(hash)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: node, byteOffset: 16)
        code.localTee(candidate)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_string_compareTo_member", 2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(candidate)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        emitLoadAt(&code, baseLocal: node, byteOffset: 0)
        code.localSet(node)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(24)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(newNode)
        code.localGet(newNode)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(bucket)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        emitStoreAt(&code, baseLocal: newNode, byteOffset: 8, valueLocal: hash)
        emitStoreAt(&code, baseLocal: newNode, byteOffset: 16, valueLocal: 0)
        code.localGet(bucket)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(newNode)
        code.i64Store(offset: 0)
        code.localGet(0)
    }

    static func consoleClosedGlobalName(fd: Int32) -> String {
        fd == 2 ? "$__kk_console_stderr_closed" : "$__kk_console_stdout_closed"
    }

    static func emitFDWrite(_ code: inout WasmCode, ctx: WasmModuleContext, fd: Int32 = 1) {
        code.i32Const(fd)
        code.i32Const(Int32(L.iovecAddress))
        code.i32Const(1)
        code.i32Const(Int32(L.nwrittenAddress))
        code.call(ctx.wasmImportFDWrite())
        code.op(WasmOpcode.drop)
    }

    static func emitConsoleClosedGuard(_ code: inout WasmCode, ctx: WasmModuleContext, fd: Int32) {
        let closedGlobal = ctx.module.addGlobal(
            initialValue: 0, name: consoleClosedGlobalName(fd: fd)
        )
        code.globalGet(closedGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    static func emitNewlineWrite(_ code: inout WasmCode, ctx: WasmModuleContext, fd: Int32) {
        code.i32Const(Int32(L.iovecAddress))
        code.i32Const(Int32(L.newlineAddress))
        code.i32Store()
        code.i32Const(Int32(L.iovecAddress + 4))
        code.i32Const(1)
        code.i32Store()
        emitFDWrite(&code, ctx: ctx, fd: fd)
    }

    static func emitPrintBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        newline: Bool,
        fd: Int32 = 1
    ) {
        emitConsoleClosedGuard(&code, ctx: ctx, fd: fd)
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_console_printable_string", 1)
        code.localSet(0)
        // iovec = { data, byteCount } — stores pop [addr, val].
        code.i32Const(Int32(L.iovecAddress))
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store()
        code.i32Const(Int32(L.iovecAddress + 4))
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store()
        emitFDWrite(&code, ctx: ctx, fd: fd)
        if newline {
            emitNewlineWrite(&code, ctx: ctx, fd: fd)
        }
        code.i64Const(0)
    }

    static func emitLiteralString(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        _ string: String
    ) {
        let offset = ctx.dataOffset(for: Array(string.utf8))
        code.i64Const(offset)
        code.i64Const(Int64(Array(string.utf8).count))
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
    }

    /// Canonicalize a pair created at the join of two otherwise valid WTF-8
    /// buffers. Valid independent surrogate halves are encoded in three bytes
    /// each; a new adjacent pair is encoded as one four-byte scalar.
    static func emitCanonicalizeConcatBoundary(
        _ code: inout WasmCode, ctx: WasmModuleContext,
        buffer: Int, leftBytes: Int, rightBytes: Int, total: Int,
        cursor: Int, high: Int, low: Int, scalar: Int
    ) {
        code.openBlock()
        for count in [leftBytes, rightBytes] {
            code.localGet(count)
            code.i64Const(3)
            code.op(WasmOpcode.i64LtU)
            code.brIf(0)
        }
        code.localGet(leftBytes)
        code.i64Const(3)
        code.op(WasmOpcode.i64Sub)
        code.localSet(cursor)

        for (offset, result, base) in [(cursor, high, 0xD800 as Int64), (leftBytes, low, 0xDC00 as Int64)] {
            code.localGet(buffer)
            code.localGet(total)
            code.localGet(offset)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
            code.i64Const((3 << 32) | base)
            code.op(WasmOpcode.i64Sub)
            code.localTee(result)
            code.i64Const(0x3FF)
            code.op(WasmOpcode.i64GtU)
            code.brIf(0)
        }
        code.localGet(high)
        code.i64Const(10)
        code.op(WasmOpcode.i64Shl)
        code.localGet(low)
        code.op(WasmOpcode.i64Add)
        code.i64Const(0x1_0000)
        code.op(WasmOpcode.i64Add)
        code.localSet(scalar)

        // Shift the suffix after the two three-byte code units down by two;
        // the new four-byte payload begins at cursor.
        for increment in [1, 3] {
            code.localGet(buffer)
            code.localGet(leftBytes)
            code.op(WasmOpcode.i64Add)
            code.i64Const(Int64(increment))
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
        }
        code.localGet(rightBytes)
        code.i64Const(3)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)

        emitFourByteUTF8Scalar(&code, buffer: buffer, byteOffset: cursor, scalar: scalar)
        code.localGet(total)
        code.i64Const(2)
        code.op(WasmOpcode.i64Sub)
        code.localSet(total)
        code.end()
    }

    static func emitFourByteUTF8Scalar(
        _ code: inout WasmCode, buffer: Int, byteOffset: Int, scalar: Int
    ) {
        for (index, shift) in [18, 12, 6, 0].enumerated() {
            code.localGet(buffer)
            code.localGet(byteOffset)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(scalar)
            if shift > 0 {
                code.i64Const(Int64(shift))
                code.op(WasmOpcode.i64ShrU)
            }
            code.i64Const(index == 0 ? 7 : 0x3F)
            code.op(WasmOpcode.i64And)
            code.i64Const(index == 0 ? 0xF0 : 0x80)
            code.op(WasmOpcode.i64Or)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Store8(offset: UInt64(index))
        }
    }

    static func emitConcatFlatBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(4)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.localSet(5)
        code.localGet(4)
        code.localGet(5)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(2)
        code.i64Const(0)
        code.localSet(3)
        code.beginCountedLoop(index: 3, limit: 4, unsigned: false)
        code.localGet(2)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.i32Store8()
        code.endCountedLoop(index: 3)
        code.i64Const(0)
        code.localSet(3)
        code.beginCountedLoop(index: 3, limit: 5, unsigned: false)
        code.localGet(2)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(4)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.i32Store8()
        code.endCountedLoop(index: 3)
        code.localGet(4)
        code.localGet(5)
        code.op(WasmOpcode.i64Add)
        code.localSet(10)
        emitCanonicalizeConcatBoundary(
            &code, ctx: ctx, buffer: 2, leftBytes: 4, rightBytes: 5, total: 10,
            cursor: 3, high: 7, low: 8, scalar: 9
        )
        code.i64Const(48)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(6)
        emitStoreAtConst(&code, baseLocal: 6, byteOffset: L.typeIDOffset, value: L.stringTypeID)
        emitStoreAtConst(&code, baseLocal: 6, byteOffset: L.stringUTF16CacheOffset, value: 0)
        emitStoreAt(&code, baseLocal: 6, byteOffset: 0, valueLocal: 2)
        // Slot +8 remains in its old byte-length representation for internal
        // users. The public UTF-16 length getter uses the separate cursor.
        emitStoreAt(&code, baseLocal: 6, byteOffset: 8, valueLocal: 10)
        emitStoreAt(&code, baseLocal: 6, byteOffset: 16, valueLocal: 10)
        emitStoreAtConst(&code, baseLocal: 6, byteOffset: 24, value: 0)
        code.localGet(6)
    }

    /// `(a, b) -> 1|0`: structural flat-string equality. Layout
    /// `{+0:data, +8:charLen, +16:byteLen, +24:hash}` — byte length and the
    /// payload are authoritative; works for data-segment and heap strings
    /// alike (unlike `elem_eq`, which can only compare heap-resident ones).
    static func emitStringEqualsFlatBody(
        _ code: inout WasmCode,
        ctx _: WasmModuleContext
    ) {
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        for operand in 0...1 {
            emitIsNullish(&code, local: operand)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
        code.localSet(2)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(3)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 0)
        code.localSet(4)
        code.openBlock()
        code.openLoop()
        code.localGet(2)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(3)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(2)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.localGet(4)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(2)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.op(WasmOpcode.i32Eq)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.endCountedLoop(index: 2)
        code.i64Const(1)
    }

    static func emitCheckedAnyToStringBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(0)
        code.globalSet(ctx.thrownGlobal)
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        code.localSet(2)
        code.globalGet(ctx.thrownGlobal)
        code.i64Truthy()
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(2)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "null")
        code.elseBranch()
        code.localGet(2)
        code.end()
    }

    /// `value, tag -> i64`: `toString` for boxed scalars. Tag 3 = String
    /// (passthrough), 2 = Bool, 9 = UInt32; every other tag falls back to
    /// signed-decimal rendering of the raw i64 (Float/Double bit patterns
    /// included — full numeric formatting is a stdlib milestone).
    static func emitAnyToStringBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(0)
        code.localSet(2)
        // Tags 5/6/7 carry raw scalar payloads and decode before every
        // object/null check — the lowering pre-guards nullable receivers (see
        // CallLowerer.emitAnyToStringWithNullGuard).
        let floatingFormatting: [(tag: Int64, nominalName: String, helper: String)] = [
            (6, "kotlin.Double", "__kk_wasm_format_double"),
            (5, "kotlin.Float", "__kk_wasm_format_float"),
        ]
        for (tag, _, helper) in floatingFormatting {
            code.localGet(1)
            code.i64Const(tag)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, helper, 1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(1)
        code.i64Const(3)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        // Only dynamic receivers can contain a narrow integer box. Pass
        // the raw payload to the same formatter as a concrete receiver.
        code.localGet(1)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_narrow_kind", 1)
        code.localSet(8)
        for kind in narrowBoxes {
            code.localGet(8)
            code.i64Const(kind.base)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.localSet(0)
            code.i64Const(kind.tag)
            code.localSet(1)
            code.end()
        }
        code.end()
        emitIsHeapObject(&code, ctx: ctx, valueLocal: 0)
        // Tag 14 is always a raw signed Int on wasm (integer boxing is the
        // identity there), so an address-valued bit pattern is a collision,
        // not an object reference to inspect.
        // UInt is likewise raw and must not load the nominal box at a
        // coincident address.
        code.localGet(1)
        code.i64Const(9)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.localGet(1)
        code.i64Const(14)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        // The other raw narrow payloads likewise cannot be heap references.
        for tag: Int64 in [4, 11, 13] {
            code.localGet(1)
            code.i64Const(tag)
            code.op(WasmOpcode.i64Ne)
            code.op(WasmOpcode.i32And)
        }
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.Long"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(0)
        code.i64Const(1)
        code.localSet(2)
        code.end()
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.ULong"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(0)
        code.i64Const(7)
        code.localSet(1)
        code.end()
        code.end()
        code.end()
        code.end()
        // Heap string object: aligned pointers inside
        // [dataEnd, heap) carrying the string typeID are already their own
        // string — covers tag-1 dispatch of collection string elements
        // (`setOf("a","b").joinToString("+")` → "a+b", not raw addresses).
        // Typed raw narrow words, UInt and ULong are not heap references.
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        for tag: Int64 in [4, 7, 9, 11, 13, 14] {
            code.localGet(1)
            code.i64Const(tag)
            code.op(WasmOpcode.i64Ne)
            code.op(WasmOpcode.i32And)
        }
        code.openIf()
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.enumEntryTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        emitOverrideConsult(
            &code, ctx: ctx, keyLocal: 0, slotOffset: 24,
            callArgs: [0], recL: 8, fnL: 9
        )
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(8)
        emitOverrideConsult(
            &code, ctx: ctx, keyLocal: 8, slotOffset: 32,
            callArgs: [0], recL: 9, fnL: 8
        )
        code.end()
        for (_, nominalName, helper) in floatingFormatting {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(Self.stableNominalTypeID(nominalName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            emitHelperCall(&code, ctx: ctx, helper, 1)
            code.op(WasmOpcode.return)
            code.end()
        }
        // boxes carry sentinel type IDs (negative constants), not nominal
        // hashes.
        for typeID in [L.listTypeID, L.arrayListTypeID] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(typeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            code.call(ctx.emittedHelperIndex(for: "__kk_wasm_list_to_string", argumentCount: 1))
            code.op(WasmOpcode.return)
            code.end()
        }
        // A subList has its own storage tag but uses the ordinary List renderer.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_to_string", 1)
        code.op(WasmOpcode.return)
        code.end()
        for (fqName, helper) in [
            ("kotlin.collections.LinkedHashSet", "__kk_wasm_list_to_string"),
            ("kotlin.collections.HashSet", "__kk_wasm_list_to_string"),
            ("kotlin.collections.Set", "__kk_wasm_list_to_string"),
            ("kotlin.collections.LinkedHashMap", "__kk_wasm_map_to_string"),
            ("kotlin.collections.HashMap", "__kk_wasm_map_to_string"),
            ("kotlin.collections.Map", "__kk_wasm_map_to_string"),
            ("kotlin.Pair", "__kk_wasm_pair_to_string"),
            ("kotlin.collections.Map.Entry", "__kk_wasm_entry_to_string"),
            ("kotlin.collections.MutableMap.MutableEntry", "__kk_wasm_entry_to_string"),
            ("kotlin.ranges.IntRange", "__kk_wasm_range_to_string"),
            ("kotlin.ranges.LongRange", "__kk_wasm_range_to_string"),
            ("kotlin.ranges.CharRange", "__kk_wasm_range_to_string"),
            ("kotlin.ranges.IntProgression", "__kk_wasm_range_to_string"),
            ("kotlin.ranges.LongProgression", "__kk_wasm_range_to_string"),
            ("kotlin.ranges.CharProgression", "__kk_wasm_range_to_string"),
            ("kotlin.collections.IndexedValue", "__kk_wasm_indexed_value_to_string"),
            ("kotlin.Triple", "__kk_wasm_triple_to_string"),
        ] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            code.call(ctx.emittedHelperIndex(for: helper, argumentCount: 1))
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_array_identity_to_string", 1)
        code.localSet(2)
        code.localGet(2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(2)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        code.end()
        code.localGet(1)
        code.i64Const(2)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "true")
        code.elseBranch()
        emitLiteralString(&code, ctx: ctx, "false")
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(4)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(2)
        emitCharToUtf8(&code, charLocal: 0, bufLocal: 2, lenLocal: 3)
        code.localGet(2)
        code.localGet(3)
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
        code.op(WasmOpcode.return)
        code.end()
        // null sentinel → "null". Tag 7 (ULong) exempts the check: its full
        // 64-bit payload can legitimately equal the sentinel's bit pattern.
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.localGet(1)
        code.i64Const(7)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "null")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "0")
        code.op(WasmOpcode.return)
        code.end()
        for (tag, mask): (Int64, Int64) in [(9, 0xFFFF_FFFF), (10, 0xFF), (11, 0xFFFF)] {
            code.localGet(1)
            code.i64Const(tag)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            code.i64Const(mask)
            code.op(WasmOpcode.i64And)
            code.localSet(0)
            code.end()
        }
        for (tag, shift): (Int64, Int64) in [(12, 56), (13, 48), (14, 32)] {
            code.localGet(1)
            code.i64Const(tag)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            code.i64Const(shift)
            code.op(WasmOpcode.i64Shl)
            code.i64Const(shift)
            code.op(WasmOpcode.i64ShrS)
            code.localSet(0)
            code.end()
        }
        // sign + magnitude (magnitude uses unsigned math so Int64.min is
        // fine). Tag 7 (ULong) skips negation entirely — the payload is
        // already the full unsigned magnitude.
        code.localGet(1)
        code.i64Const(7)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.localSet(2)
        code.i64Const(0)
        code.localSet(7)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.i64ExtendFromComparison()
        code.localSet(7)
        code.localGet(7)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.localGet(0)
        code.op(WasmOpcode.i64Sub)
        code.localSet(2)
        code.elseBranch()
        code.localGet(0)
        code.localSet(2)
        code.end()
        code.end()
        code.localGet(2)
        code.localSet(3)
        code.i64Const(0)
        code.localSet(4)
        code.openBlock()
        code.openLoop()
        code.localGet(3)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(4)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(4)
        code.localGet(3)
        code.i64Const(10)
        code.op(WasmOpcode.i64DivU)
        code.localSet(3)
        code.br(0)
        code.end()
        code.end()
        code.localGet(4)
        code.localGet(7)
        code.op(WasmOpcode.i64Add)
        code.localSet(4)
        code.localGet(4)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(5)
        code.localGet(4)
        code.localSet(6)
        code.openBlock()
        code.openLoop()
        code.localGet(2)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(6)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(6)
        code.localGet(5)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(6)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.localGet(2)
        code.i64Const(10)
        code.op(WasmOpcode.i64RemU)
        code.i64Const(48)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.localGet(2)
        code.i64Const(10)
        code.op(WasmOpcode.i64DivU)
        code.localSet(2)
        code.br(0)
        code.end()
        code.end()
        code.localGet(7)
        code.i64Truthy()
        code.openIf()
        code.localGet(5)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(0x2D)
        code.i32Store8()
        code.end()
        code.localGet(5)
        code.localGet(4)
        emitHelperCall(&code, ctx: ctx, "__kk_string_literal_from_utf8", 2)
    }

    static func emitStringBuilderNewBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        withInitial: Bool
    ) {
        let sbL = withInitial ? 1 : 0
        code.i64Const(3)
        code.i64Const(L.stringBuilderTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(sbL)
        if withInitial {
            emitStoreAt(&code, baseLocal: sbL, byteOffset: 16, valueLocal: 0)
        }
        code.localGet(sbL)
    }

    static func emitStringBuilderAppendObjBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let sL = 2
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 1)
        code.localSet(sL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitStoreAt(&code, baseLocal: 0, byteOffset: 16, valueLocal: sL)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localGet(sL)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(sL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: 16, valueLocal: sL)
        code.end()
        code.localGet(0)
    }
}
