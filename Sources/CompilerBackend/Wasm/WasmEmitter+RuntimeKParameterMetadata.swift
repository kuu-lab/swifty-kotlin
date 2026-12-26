import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  static let kparameterMetadataGetters: Set<String> = [
    "__kk_kparameter_get_index", "__kk_kparameter_get_name",
    "__kk_kparameter_is_optional", "__kk_kparameter_is_vararg",
    "__kk_kparameter_get_kind", "__kk_kparameter_is_runtime",
  ]

  static func emitKParameterMetadataGetterBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String
  ) {
    let missing: Int64
    switch name {
    case "__kk_kparameter_get_index", "__kk_kparameter_get_name": missing = L.nullSentinel
    case "__kk_kparameter_get_kind": missing = 3  // Native defaults to VALUE.
    default: missing = 0
    }
    // Mirror the existing reflected-type accessor, using the full typed
    // parameter box bounds before inspecting any fields.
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
    code.i64Const(missing)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kparameterTypeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    code.i64Const(missing)
    code.op(WasmOpcode.return)
    code.end()
    switch name {
    case "__kk_kparameter_get_index":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_kparameter_get_name":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
    case "__kk_kparameter_is_optional", "__kk_kparameter_is_vararg":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 40)
      code.i64Const(name == "__kk_kparameter_is_optional" ? 1 : 2)
      code.op(WasmOpcode.i64And)
      code.i64Truthy()
      code.i64ExtendFromComparison()
    case "__kk_kparameter_get_kind":
      // Internal INSTANCE/EXTENSION_RECEIVER/VALUE/CONTEXT encoding
      // differs from the Kotlin declaration's ordinal sequence.
      for (kind, ordinal): (Int64, Int64) in [(0, 0), (1, 2), (3, 1)] {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 48)
        code.i64Const(kind)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(ordinal)
        code.op(WasmOpcode.return)
        code.end()
      }
      code.i64Const(3)
    case "__kk_kparameter_is_runtime":
      code.i64Const(1)
    default:
      preconditionFailure("Unknown KParameter metadata getter")
    }
  }
}
