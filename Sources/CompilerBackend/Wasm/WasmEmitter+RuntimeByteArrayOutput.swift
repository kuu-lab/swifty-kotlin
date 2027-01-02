import Foundation
import CompilerCore
import RuntimeABI

extension WasmRuntimeHelpers {
    private static let byteOutputBufferOffset: Int64 = 16
    private static let byteOutputCountOffset: Int64 = 24
    private static let byteOutputCapacityLimit: Int64 = ((1 << 32) - 16) / 8

    static func emitByteOutputGuard(_ code: inout WasmCode, ctx: WasmModuleContext) {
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
        code.i64Const(stableNominalTypeID("java.io.ByteArrayOutputStream"))
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        // There is no other Wasm OutputStream carrier implemented yet.
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    private static func emitByteOutputAllocationFailure(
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

    private static func emitByteOutputAppendInt(
        _ code: inout WasmCode, ctx: WasmModuleContext, local: Int
    ) {
        code.localGet(local)
        code.i64Const(14) // raw signed Int, not an erased heap reference
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    private static func emitByteOutputAppendLiteral(
        _ code: inout WasmCode, ctx: WasmModuleContext, text: String
    ) {
        emitLiteralString(&code, ctx: ctx, text)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitByteOutputNewBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, defaultCapacity: Bool
    ) {
        let buffer = defaultCapacity ? 0 : 1
        let object = buffer + 1
        if defaultCapacity {
            code.i64Const(32)
        } else {
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Negative initial size: ")
            emitByteOutputAppendInt(&code, ctx: ctx, local: 0)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
            code.end()
            code.localGet(0)
        }
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitByteOutputAllocationFailure(&code, ctx: ctx, throwing: !defaultCapacity)
        code.end()
        code.i64Const(4)
        code.i64Const(stableNominalTypeID("java.io.ByteArrayOutputStream"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(object)
        emitStoreAt(&code, baseLocal: object, byteOffset: byteOutputBufferOffset, valueLocal: buffer)
        emitStoreAtConst(&code, baseLocal: object, byteOffset: byteOutputCountOffset, value: 0)

        let closeNames = ["kotlin.io.Closeable", "java.io.Closeable", "kotlin.AutoCloseable", "java.lang.AutoCloseable"]
        for (child, parent) in [("java.io.ByteArrayOutputStream", "java.io.OutputStream")]
            + closeNames.map({ ("java.io.OutputStream", $0) })
        {
            code.i64Const(stableNominalTypeID(child))
            code.i64Const(stableNominalTypeID(parent))
            emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
            code.op(WasmOpcode.drop)
        }
        func bridgeTableSlot(_ slot: RuntimeOutputStreamVTableSlot) -> Int64 {
            let link = slot.byteArrayBridgeLinkName
            guard let spec = RuntimeABISpec.byName[link] else {
                preconditionFailure("Missing OutputStream ABI for \(link)")
            }
            let hasOutThrown = spec.parameters.last?.type == .nullableIntptrPointer
            precondition(spec.isThrowing == hasOutThrown)
            let arity = spec.parameters.count - (hasOutThrown ? 1 : 0)
            return Int64(ctx.module.tableSlot(
                forFunction: ctx.emittedHelperIndex(for: link, argumentCount: arity)
            ))
        }
        for slot in RuntimeOutputStreamVTableSlot.allCases {
            let tableSlot = bridgeTableSlot(slot)
            code.localGet(object)
            code.i64Const(Int64(slot.rawValue))
            code.i64Const(tableSlot)
            emitHelperCall(&code, ctx: ctx, "__kk_object_register_vtable_method", 3)
            code.op(WasmOpcode.drop)
            if slot == .description {
                code.localGet(object)
                code.i64Const(tableSlot)
                emitHelperCall(&code, ctx: ctx, "kk_object_register_any_to_string", 2)
                code.op(WasmOpcode.drop)
            }
        }
        let closeSlot = bridgeTableSlot(.close)
        code.localGet(object)
        code.i64Const(0)
        code.i64Const(0)
        code.i64Const(closeSlot)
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

    static func emitByteOutputSizeOrResetBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, reset: Bool
    ) {
        emitByteOutputGuard(&code, ctx: ctx)
        if reset {
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: byteOutputCountOffset, value: 0)
            code.i64Const(0)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        }
    }

    private static func emitByteOutputCopyWords(
        _ code: inout WasmCode, destination: Int, source: Int, count: Int
    ) {
        code.localGet(destination)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(source)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(count)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
    }

    static func emitByteOutputReserveBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let count = 2, required = 3, buffer = 4, capacity = 5
        emitByteOutputGuard(&code, ctx: ctx)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localSet(count)
        // Checked callers provide a nonnegative array range or one byte.
        code.localGet(1)
        code.i64Const(byteOutputCapacityLimit)
        code.localGet(count)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitByteOutputAllocationFailure(&code, ctx: ctx, throwing: true)
        code.end()
        code.localGet(count)
        code.localGet(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(required)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputBufferOffset)
        code.localSet(buffer)
        emitLoadAt(&code, baseLocal: buffer, byteOffset: L.metaOffset)
        code.localTee(capacity)
        code.localGet(required)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.localGet(capacity)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localTee(capacity)
        code.localGet(required)
        code.op(WasmOpcode.i64LtU)
        code.localGet(capacity)
        code.i64Const(byteOutputCapacityLimit)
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
        emitByteOutputAllocationFailure(&code, ctx: ctx, throwing: true)
        code.end()
        emitByteOutputCopyWords(&code, destination: capacity, source: buffer, count: count)
        code.localGet(capacity)
        code.localSet(buffer)
        emitStoreAt(&code, baseLocal: 0, byteOffset: byteOutputBufferOffset, valueLocal: buffer)
        code.end()
        code.localGet(buffer)
    }

    private static func emitByteOutputCheckArray(
        _ code: inout WasmCode, ctx: WasmModuleContext, message: String
    ) {
        code.localGet(1)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(1)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, message)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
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

    private static func emitByteOutputTruncate(_ code: inout WasmCode) {
        code.i64Const(56)
        code.op(WasmOpcode.i64Shl)
        code.i64Const(56)
        code.op(WasmOpcode.i64ShrS)
    }

    static func emitByteOutputWriteByteBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let buffer = 2, count = 3
        code.localGet(0)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_byte_output_reserve", 2)
        code.localTee(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localSet(count)
        code.localGet(buffer)
        code.localGet(count)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(1)
        emitByteOutputTruncate(&code)
        code.i64Store(offset: 0)
        emitAddress(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localGet(count)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
        code.i64Const(0)
    }

    static func emitByteOutputWriteBytesBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitByteOutputGuard(&code, ctx: ctx)
        emitByteOutputCheckArray(&code, ctx: ctx, message: "expected ByteArray/List<Int> buffer")
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_output_stream_write_range", 4)
    }

    static func emitByteOutputWriteRangeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let size = 4, buffer = 5, index = 6
        emitByteOutputGuard(&code, ctx: ctx)
        emitByteOutputCheckArray(&code, ctx: ctx, message: "expected ByteArray")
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
        emitByteOutputAppendInt(&code, ctx: ctx, local: 2)
        emitByteOutputAppendLiteral(&code, ctx: ctx, text: ", ")
        emitByteOutputAppendInt(&code, ctx: ctx, local: 2)
        emitByteOutputAppendLiteral(&code, ctx: ctx, text: " + ")
        emitByteOutputAppendInt(&code, ctx: ctx, local: 3)
        emitByteOutputAppendLiteral(&code, ctx: ctx, text: ") out of bounds for length ")
        emitByteOutputAppendInt(&code, ctx: ctx, local: size)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
        code.end()
        code.localGet(0)
        code.localGet(3)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_byte_output_reserve", 2)
        code.localTee(buffer)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localSet(size)
        code.i64Const(0)
        code.localSet(index)
        code.openBlock()
        code.openLoop()
        code.localGet(index)
        code.localGet(3)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(buffer)
        code.localGet(size)
        code.localGet(index)
        code.op(WasmOpcode.i64Add)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(1)
        code.localGet(2)
        code.localGet(index)
        code.op(WasmOpcode.i64Add)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 0)
        emitByteOutputTruncate(&code)
        code.i64Store(offset: 0)
        code.localGet(index)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(index)
        code.br(0)
        code.end()
        code.end()
        emitAddress(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localGet(size)
        code.localGet(3)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
        code.i64Const(0)
    }

    static func emitByteOutputSnapshotBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let size = 1, array = 2
        emitByteOutputGuard(&code, ctx: ctx)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputCountOffset)
        code.localTee(size)
        emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
        code.localTee(array)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitByteOutputAllocationFailure(&code, ctx: ctx, throwing: false)
        code.end()
        emitStoreAtConst(
            &code, baseLocal: array, byteOffset: L.typeIDOffset,
            value: stableNominalTypeID("kotlin.ByteArray")
        )
        code.localGet(array)
        code.op(WasmOpcode.i32WrapI64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: byteOutputBufferOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(size)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryCopySubopcode)
        code.u(0)
        code.u(0)
        code.localGet(array)
    }
}
