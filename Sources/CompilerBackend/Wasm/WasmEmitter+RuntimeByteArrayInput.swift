import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static let byteInputArrayOffset: Int64 = 16
    private static let byteInputPositionOffset: Int64 = 24
    private static let byteInputEndOffset: Int64 = 32
    private static let byteInputMarkOffset: Int64 = 40

    static func emitByteInputGuard(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(48)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("java.io.ByteArrayInputStream"))
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        // There is no other Wasm InputStream carrier implemented yet.
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    private static func emitByteInputCheckArray(
        _ code: inout WasmCode, ctx: WasmModuleContext, local: Int, message: String
    ) {
        code.localGet(local)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(local)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, message)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: local, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.ByteArray"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        // The old List<Int> convenience route is not a byte-array storage
        // carrier. Do not reinterpret its object fields as bytes.
        emitLiteralString(&code, ctx: ctx, message)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
    }


    static func emitByteInputNewBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        let range = name == "__kk_bytearray_inputStream_range"
        let pos = range ? 3 : 1, end = pos + 1, object = pos + 2
        emitByteInputCheckArray(&code, ctx: ctx, local: 0, message: name == "__kk_bytearrayinputstream_new"
            ? "expected ByteArray/List<Int> buffer" : "expected ByteArray handle")
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localSet(end)
        if range {
            // The Native extension explicitly rejects an invalid range.
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.localGet(2)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.op(WasmOpcode.i32Or)
            code.localGet(1)
            code.localGet(end)
            code.localGet(2)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i64GtS)
            code.op(WasmOpcode.i32Or)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "offset=")
            emitByteInputAppendInt(&code, ctx: ctx, local: 1)
            emitByteInputAppendText(&code, ctx: ctx, " length=")
            emitByteInputAppendInt(&code, ctx: ctx, local: 2)
            emitByteInputAppendText(&code, ctx: ctx, " size=")
            emitByteInputAppendInt(&code, ctx: ctx, local: end)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
            code.end()
            code.localGet(1)
            code.localSet(pos)
            code.localGet(1)
            code.localGet(2)
            code.op(WasmOpcode.i64Add)
            code.localSet(end)
        }
        code.i64Const(6)
        code.i64Const(stableNominalTypeID("java.io.ByteArrayInputStream"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(object)
        emitStoreAt(&code, baseLocal: object, byteOffset: byteInputArrayOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: object, byteOffset: byteInputPositionOffset, valueLocal: pos)
        emitStoreAt(&code, baseLocal: object, byteOffset: byteInputEndOffset, valueLocal: end)
        emitStoreAt(&code, baseLocal: object, byteOffset: byteInputMarkOffset, valueLocal: pos)
        let closeNames = ["kotlin.io.Closeable", "java.io.Closeable", "kotlin.AutoCloseable", "java.lang.AutoCloseable"]
        for (child, parent) in [("java.io.ByteArrayInputStream", "java.io.InputStream")]
            + closeNames.map({ ("java.io.InputStream", $0) })
        {
            code.i64Const(stableNominalTypeID(child))
            code.i64Const(stableNominalTypeID(parent))
            emitHelperCall(&code, ctx: ctx, "kk_type_register_super", 2)
            code.op(WasmOpcode.drop)
        }
        for (slot, helper, arity) in [
            (1, "__kk_input_stream_read", 1),
            (2, "__kk_input_stream_available_throwing", 1),
            (3, "__kk_input_stream_skip", 2),
            (4, "__kk_input_stream_read_bytes", 2),
            (5, "__kk_input_stream_read_bytes", 2),
            (6, "__kk_input_stream_read_range", 4),
            (7, "__kk_input_stream_readAllBytes", 1),
            (8, "__kk_input_stream_mark", 2),
            (9, "__kk_input_stream_reset", 1),
            (10, "__kk_input_stream_mark_supported", 1),
            (11, "__kk_input_stream_close_throwing", 1),
        ] {
            code.localGet(object)
            code.i64Const(Int64(slot))
            code.i64Const(Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: arity))))
            emitHelperCall(&code, ctx: ctx, "kk_object_register_vtable_method", 3)
            code.op(WasmOpcode.drop)
        }
        code.localGet(object)
        code.i64Const(0)
        code.i64Const(0)
        code.i64Const(Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "__kk_input_stream_close_throwing", argumentCount: 1
        ))))
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
        code.op(WasmOpcode.drop)
        for name in closeNames {
            code.localGet(object)
            code.i64Const(stableNominalTypeID(name))
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
            code.op(WasmOpcode.drop)
        }
        code.localGet(object)
    }

    private static func emitByteInputAppendInt(_ code: inout WasmCode, ctx: WasmModuleContext, local: Int) {
        code.localGet(local)
        code.i64Const(14) // raw signed Int, not an erased heap reference
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    private static func emitByteInputAppendText(_ code: inout WasmCode, ctx: WasmModuleContext, _ text: String) {
        emitLiteralString(&code, ctx: ctx, text)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    private static func emitByteInputRemaining(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputEndOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
        code.op(WasmOpcode.i64Sub)
    }

    private static func emitByteInputAdvance(_ code: inout WasmCode, count: Int) {
        emitAddress(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
        code.localGet(count)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
    }

    static func emitByteInputReadBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitByteInputGuard(&code, ctx: ctx)
        emitByteInputRemaining(&code)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(-1)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputArrayOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
        emitHelperCall(&code, ctx: ctx, "kk_array_get_inbounds", 2)
        code.i64Const(255)
        code.op(WasmOpcode.i64And)
        code.localSet(1)
        code.i64Const(1)
        code.localSet(2)
        emitByteInputAdvance(&code, count: 2)
        code.localGet(1)
    }

    static func emitByteInputSimpleBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        emitByteInputGuard(&code, ctx: ctx)
        switch name {
        case "__kk_input_stream_available_throwing":
            emitByteInputRemaining(&code)
        case "__kk_input_stream_mark":
            emitAddress(&code, baseLocal: 0, byteOffset: byteInputMarkOffset)
            emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
            code.i64Store(offset: 0)
            code.i64Const(0)
        case "__kk_input_stream_reset":
            emitAddress(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
            emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputMarkOffset)
            code.i64Store(offset: 0)
            code.i64Const(0)
        case "__kk_input_stream_mark_supported":
            code.i64Const(1)
        case "__kk_input_stream_skip":
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64LeS)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitByteInputRemaining(&code)
            code.localSet(2)
            code.localGet(1)
            code.localGet(2)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            code.localGet(1)
            code.localSet(2)
            code.end()
            emitByteInputAdvance(&code, count: 2)
            code.localGet(2)
        default:
            // ByteArrayInputStream.close() intentionally has no effect.
            precondition(name == "__kk_input_stream_close_throwing")
            code.i64Const(0)
        }
    }

    static func emitByteInputReadBytesBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitByteInputGuard(&code, ctx: ctx)
        emitByteInputCheckArray(&code, ctx: ctx, local: 1, message: "expected ByteArray/List<Int> buffer")
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_input_stream_read_range", 4)
    }

    static func emitByteInputReadRangeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let size = 4, copied = 5
        emitByteInputGuard(&code, ctx: ctx)
        emitByteInputCheckArray(&code, ctx: ctx, local: 1, message: "expected ByteArray")
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaOffset)
        code.localSet(size)
        code.localGet(2)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(3)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.localGet(2)
        code.localGet(size)
        code.localGet(3)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Range [")
        emitByteInputAppendInt(&code, ctx: ctx, local: 2)
        emitByteInputAppendText(&code, ctx: ctx, ", ")
        emitByteInputAppendInt(&code, ctx: ctx, local: 2)
        emitByteInputAppendText(&code, ctx: ctx, " + ")
        emitByteInputAppendInt(&code, ctx: ctx, local: 3)
        emitByteInputAppendText(&code, ctx: ctx, ") out of bounds for length ")
        emitByteInputAppendInt(&code, ctx: ctx, local: size)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
        code.end()
        emitByteInputRemaining(&code)
        code.localTee(copied)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(-1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(3)
        code.localGet(copied)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(3)
        code.localSet(copied)
        code.end()
        // memory.copy is overlap-safe if the destination is the backing array.
        code.localGet(1)
        code.localGet(2)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputArrayOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteInputPositionOffset)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(copied)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        emitByteInputAdvance(&code, count: copied)
        code.localGet(copied)
    }

    static func emitByteInputReadAllBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitByteInputGuard(&code, ctx: ctx)
        emitByteInputRemaining(&code)
        code.localTee(1)
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_out_of_memory_error_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitStoreAtConst(&code, baseLocal: 2, byteOffset: L.typeIDOffset, value: stableNominalTypeID("kotlin.ByteArray"))
        code.localGet(0)
        code.localGet(2)
        code.i64Const(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_input_stream_read_range", 4)
        code.op(WasmOpcode.drop)
        code.localGet(2)
    }
}
