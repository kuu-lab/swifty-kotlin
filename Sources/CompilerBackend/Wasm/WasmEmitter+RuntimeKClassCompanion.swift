import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static func emitKClassCompanionObjectBody(
    _ code: inout WasmCode, ctx: WasmModuleContext
  ) {
    let entry = 1
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64LtU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(88)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64GtU)
    code.op(WasmOpcode.i32Or)
    code.openIf()
    code.i64Const(L.nullSentinel)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kclassTypeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    code.i64Const(L.nullSentinel)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
    code.localTee(entry)
    code.op(WasmOpcode.i64Eqz)
    code.openIf()
    code.i64Const(L.nullSentinel)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: L.regHeadOffset)
    code.localSet(entry)
    emitBeginReglistLoop(&code, entryLocal: entry)
    // kind 5 is the existing compiler companion registration. As in
    // Native, invalid zero-token registrations do not replace a valid row.
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(5)
    code.op(WasmOpcode.i64Eq)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
    code.i64Const(2)
    code.op(WasmOpcode.i64Eq)
    code.op(WasmOpcode.i32And)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    code.op(WasmOpcode.i64Eqz)
    code.op(WasmOpcode.i32Eqz)
    code.op(WasmOpcode.i32And)
    code.openIf()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 40)
    emitHelperCall(&code, ctx: ctx, "__kk_kclass_create", 2)
    code.op(WasmOpcode.return)
    code.end()
    emitEndReglistLoop(&code, entryLocal: entry)
    code.i64Const(L.nullSentinel)
  }
}
