import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static let ktypeParameterNameGetters: Set<String> = [
    "__kk_ktypeparameter_is_runtime",
    "__kk_ktypeparameter_get_name",
  ]

  static func emitKTypeParameterNameOrBoundsBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String
  ) {
    // The compiler-created KTypeParameter box carries the name directly;
    // unrelated implementations should continue through the source itable.
    let missing = name == "__kk_ktypeparameter_get_name" ? L.nullSentinel : 0
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64LtU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(56)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64GtU)
    code.op(WasmOpcode.i32Or)
    code.openIf()
    code.i64Const(missing)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.ktypeParameterTypeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    code.i64Const(missing)
    code.op(WasmOpcode.return)
    code.end()
    switch name {
    case "__kk_ktypeparameter_get_name":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
    case "__kk_ktypeparameter_is_runtime":
      code.i64Const(1)
    case "__kk_ktypeparameter_set_upper_bounds":
      emitStoreAt(&code, baseLocal: 0, byteOffset: 48, valueLocal: 1)
      code.i64Const(0)
    default:
      preconditionFailure("Unknown KTypeParameter metadata operation")
    }
  }
}
