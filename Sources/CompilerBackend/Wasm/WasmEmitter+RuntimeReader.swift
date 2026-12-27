import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static func emitReaderFailure(
        _ code: inout WasmCode, ctx: WasmModuleContext, ctor: String
    ) {
        emitHelperCall(&code, ctx: ctx, ctor, 1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(-1)
        code.op(WasmOpcode.return)
    }

    private static func emitReaderCheckBuffer(_ code: inout WasmCode, ctx: WasmModuleContext) {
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
        emitLiteralString(&code, ctx: ctx, "expected CharArray buffer")
        emitReaderFailure(&code, ctx: ctx, ctor: "__kk_illegal_argument_exception_new_message")
        code.end()
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("kotlin.CharArray"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "expected CharArray buffer")
        emitReaderFailure(&code, ctx: ctx, ctor: "__kk_illegal_argument_exception_new_message")
        code.end()
    }

    private static func emitReaderAppendInt(_ code: inout WasmCode, ctx: WasmModuleContext, local: Int) {
        code.localGet(local)
        code.i64Const(14) // raw signed Int, not an erased heap reference
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    private static func emitReaderAppendText(_ code: inout WasmCode, ctx: WasmModuleContext, _ text: String) {
        emitLiteralString(&code, ctx: ctx, text)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    static func emitReaderReadBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        emitReaderCheckBuffer(&code, ctx: ctx)
        code.localGet(0)
        code.localGet(1)
        code.i64Const(0)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.metaOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_reader_read_range", 4)
    }

    static func emitReaderReadRangeBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let size = 4, method = 5, result = 6
        // The only supported Reader carrier here is an ordinary Kotlin object
        // whose slot zero owns read(CharArray, Int, Int).
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID("java.io.Reader"))
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_is_assignable", 2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()

        emitReaderCheckBuffer(&code, ctx: ctx)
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
        emitLiteralString(&code, ctx: ctx, "offset=")
        emitReaderAppendInt(&code, ctx: ctx, local: 2)
        emitReaderAppendText(&code, ctx: ctx, " length=")
        emitReaderAppendInt(&code, ctx: ctx, local: 3)
        emitReaderAppendText(&code, ctx: ctx, " size=")
        emitReaderAppendInt(&code, ctx: ctx, local: size)
        emitReaderFailure(&code, ctx: ctx, ctor: "__kk_index_out_of_bounds_exception_new_message")
        code.end()

        // Forward even a zero-length read to the source override; it may be
        // observable, or may throw because the Reader has been closed.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.vtableSlotOffset)
        code.localTee(method)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: method, byteOffset: 0)
        code.localTee(method)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(method)
        code.i64Const(Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "__kk_reader_read_range", argumentCount: 4
        ))))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        // Missing or external self-referential slots are not actual overrides.
        code.op(WasmOpcode.unreachable)
        code.end()
        for local in 0..<4 { code.localGet(local) }
        code.localGet(method)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(4)))
        code.localSet(result)
        code.globalGet(ctx.thrownGlobal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.localGet(result)
        code.elseBranch()
        code.i64Const(-1)
        code.end()
    }
}
