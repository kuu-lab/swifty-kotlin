import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static func emitKClassCompanionObjectBody(
    _ code: inout WasmCode, ctx: WasmModuleContext
  ) {
    let entry = 1
    emitKClassRegistrationHead(&code, ctx: ctx, entry: entry, minimumBytes: 88, missing: L.nullSentinel)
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
