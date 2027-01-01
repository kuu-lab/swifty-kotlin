import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static func emitKClassObjectInstanceBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    let entry = 1
    let initializer = 2
    // Native's throwing bridge resets its outgoing exception slot.
    code.i64Const(0)
    code.globalSet(ctx.thrownGlobal)
    emitKClassRegistrationHead(&code, ctx: ctx, entry: entry, minimumBytes: 88, missing: L.nullSentinel)
    emitBeginReglistLoop(&code, entryLocal: entry)
    // appendKClassObjectRegistration supplies the allocated singleton
    // and its no-argument ensure-init function as a table index.
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(2)
    code.op(WasmOpcode.i64Eq)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
    code.i64Const(2)
    code.op(WasmOpcode.i64Eq)
    code.op(WasmOpcode.i32And)
    code.openIf()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 40)
    code.localTee(initializer)
    code.i64Truthy()
    code.openIf()
    code.localGet(initializer)
    code.op(WasmOpcode.i32WrapI64)
    code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(0)))
    code.op(WasmOpcode.drop)
    // Retain the exact throwable produced by the initializer; the
    // generated caller owns the capture/clear operation.
    code.globalGet(ctx.thrownGlobal)
    code.i64Truthy()
    code.openIf()
    code.i64Const(L.nullSentinel)
    code.op(WasmOpcode.return)
    code.end()
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    code.op(WasmOpcode.return)
    code.end()
    emitEndReglistLoop(&code, entryLocal: entry)
    code.i64Const(L.nullSentinel)
  }
}
