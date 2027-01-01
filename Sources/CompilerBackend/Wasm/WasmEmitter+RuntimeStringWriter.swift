import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    // StringWriter owns a growable UTF-16 word array and logical length.
    // The ordinary object header/vtable/itable slots are unchanged.
    private static let stringWriterBufferOffset: Int64 = 16
    private static let stringWriterCountOffset: Int64 = 24
    private static let stringWriterCapacityLimit: Int64 = ((1 << 32) - 16) / 8

    static func emitStringWriterGuard(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("java.io.StringWriter"))
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    private static func emitStringWriterAllocationFailure(
        _ code: inout WasmCode, ctx: WasmModuleContext, throwing: Bool
    ) {
        if throwing {
            emitHelperCall(&code, ctx: ctx, "__kk_out_of_memory_error_new", 0)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
        } else {
            code.op(WasmOpcode.unreachable)
        }
    }

    static func emitStringWriterNewBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, defaultCapacity: Bool
    ) {
        let buffer = defaultCapacity ? 0 : 1
        let object = buffer + 1
        if defaultCapacity {
            code.i64Const(16)
        } else {
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Negative buffer size")
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
            code.end()
            code.localGet(0)
        }
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitStringWriterAllocationFailure(&code, ctx: ctx, throwing: !defaultCapacity)
        code.end()
        code.i64Const(4)
        code.i64Const(stableNominalTypeID("java.io.StringWriter"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(object)
        emitStoreAt(&code, baseLocal: object, byteOffset: stringWriterBufferOffset, valueLocal: buffer)
        emitStoreAtConst(&code, baseLocal: object, byteOffset: stringWriterCountOffset, value: 0)

        // Match the native runtime's Writer ownership: the synthetic Writer
        // layout has write/flush/close at slots 0/1/2 and all Closeable aliases.
        let closeNames = ["kotlin.AutoCloseable", "kotlin.io.Closeable", "java.io.Closeable", "java.lang.AutoCloseable"]
        for (child, parent) in [("java.io.StringWriter", "java.io.Writer")]
            + closeNames.map({ ("java.io.Writer", $0) })
        {
            code.i64Const(stableNominalTypeID(child))
            code.i64Const(stableNominalTypeID(parent))
            emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
            code.op(WasmOpcode.drop)
        }
        for (slot, helper, arity) in [
            (0, "__kk_buffered_writer_write", 2),
            (1, "__kk_buffered_writer_flush", 1),
            (2, "__kk_buffered_writer_close_throwing", 1),
        ] {
            code.localGet(object)
            code.i64Const(Int64(slot))
            code.i64Const(Int64(ctx.module.tableSlot(
                forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: arity)
            )))
            emitHelperCall(&code, ctx: ctx, "kk_object_register_vtable_method", 3)
            code.op(WasmOpcode.drop)
        }
        let closeSlot = Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "__kk_buffered_writer_close_throwing", argumentCount: 1
        )))
        for (slot, name) in closeNames.enumerated() {
            code.localGet(object)
            code.i64Const(stableNominalTypeID(name))
            code.i64Const(Int64(slot))
            emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
            code.op(WasmOpcode.drop)
            code.localGet(object)
            code.i64Const(Int64(slot))
            code.i64Const(0)
            code.i64Const(closeSlot)
            emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
            code.op(WasmOpcode.drop)
        }
        code.localGet(object)
        code.i64Const(Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "__kk_string_writer_to_string", argumentCount: 1
        ))))
        emitHelperCall(&code, ctx: ctx, "kk_object_register_any_to_string", 2)
        code.op(WasmOpcode.drop)
        code.localGet(object)
    }

    static func emitStringWriterWriteBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let added = 2, count = 3, required = 4, buffer = 5, capacity = 6
        emitStringWriterGuard(&code, ctx: ctx)
        code.localGet(1)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64LtU)
        code.localGet(1)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64GeU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
        code.localTee(added)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: stringWriterCountOffset)
        code.localSet(count)
        code.localGet(count)
        code.localGet(added)
        code.op(WasmOpcode.i64Add)
        code.localTee(required)
        code.i64Const(stringWriterCapacityLimit)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitStringWriterAllocationFailure(&code, ctx: ctx, throwing: true)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: stringWriterBufferOffset)
        code.localSet(buffer)
        emitLoadAt(&code, baseLocal: buffer, byteOffset: L.metaOffset)
        code.localTee(capacity)
        code.localGet(required)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        // Grows geometrically; use the exact required count if doubling
        // would exceed wasm32's addressable storage. Never expose capacity.
        code.localGet(capacity)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localTee(capacity)
        code.localGet(required)
        code.op(WasmOpcode.i64LtU)
        code.localGet(capacity)
        code.i64Const(stringWriterCapacityLimit)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(required)
        code.localSet(capacity)
        code.end()
        code.localGet(capacity)
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(capacity)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitStringWriterAllocationFailure(&code, ctx: ctx, throwing: true)
        code.end()
        code.localGet(capacity)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(buffer)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(count)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.localGet(capacity)
        code.localSet(buffer)
        emitStoreAt(&code, baseLocal: 0, byteOffset: stringWriterBufferOffset, valueLocal: buffer)
        code.end()
        code.localGet(1)
        code.i64Const(0)
        code.localGet(added)
        code.localGet(buffer)
        code.localGet(count)
        emitHelperCall(&code, ctx: ctx, "__kk_string_copy_into_chararray", 5)
        code.op(WasmOpcode.drop)
        emitStoreAt(&code, baseLocal: 0, byteOffset: stringWriterCountOffset, valueLocal: required)
        code.i64Const(0)
    }

    /// The existing Wasm StringWriter box is always open, even after close.
    /// Validate the caller's CharArray range before the unchecked UTF-16
    /// conversion and reuse the ordinary box write operation.
    static func emitStringWriterRangeWriteBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitStringWriterGuard(&code, ctx: ctx)
        emitIsNullish(&code, local: 1)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "expected CharArray buffer")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        // Signed bounds without offset + length overflow.
        code.localGet(2)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(3)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new", argumentCount: 0)
        code.end()
        code.localGet(2)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaOffset)
        code.localGet(3)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new", argumentCount: 0)
        code.end()
        code.localGet(3)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        code.localGet(2)
        code.localGet(2)
        code.localGet(3)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "__kk_chararray_range_to_string", 3)
        emitHelperCall(&code, ctx: ctx, "__kk_buffered_writer_write", 2)
    }

    static func emitStringWriterToStringBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitStringWriterGuard(&code, ctx: ctx)
        emitLoadAt(&code, baseLocal: 0, byteOffset: stringWriterBufferOffset)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: stringWriterCountOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_chararray_range_to_string", 3)
    }
}
