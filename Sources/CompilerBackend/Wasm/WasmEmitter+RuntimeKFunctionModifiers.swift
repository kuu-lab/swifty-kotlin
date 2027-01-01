import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  // Matches RuntimeKFunctionFlags and the callable-reference tag ABI.
  static let kfunctionModifierFlagMasks: [String: Int64] = [
    "__kk_kfunction_is_suspend": 1,
    "__kk_kfunction_is_inline": 2,
    "__kk_kfunction_is_operator": 4,
    "__kk_kfunction_is_infix": 8,
    "__kk_kfunction_is_external": 16,
  ]

  // Callable references retain their invocable value. Metadata is keyed by
  // that exact value, separately from KCallable's visibility flags (kind 14).
  static let functionModifierRegistrationKind: Int64 = 19
  static let propertyModifierRegistrationKind: Int64 = 20

  static func emitCallableModifierTagBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, isFunction: Bool
  ) {
    code.localGet(0)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
    code.i64Const(isFunction ? functionModifierRegistrationKind : propertyModifierRegistrationKind)
    code.i64Const(2) // existing modifier flags, then exact callable name
    if isFunction {
      code.localGet(4)
    } else {
      code.i64Const(0)
    }
    code.localGet(1)
    for _ in 0..<6 { code.i64Const(0) }
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_reglist_add", 11)
    code.op(WasmOpcode.drop)
    code.localGet(0)
  }

  private static func emitKCallableTagResult(
    _ code: inout WasmCode, ctx: WasmModuleContext, entry: Int,
    result: (inout WasmCode) -> Void
  ) {
    // Native's callableRefMetadata map is keyed by the exact callable
    // value, not nominal KCallable conformance or ancillary registration.
    code.localGet(0)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
    code.localTee(entry)
    code.i64Truthy()
    code.openIf()
    emitLoadAt(&code, baseLocal: entry, byteOffset: L.regHeadOffset)
    code.localSet(entry)
    emitBeginReglistLoop(&code, entryLocal: entry)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(functionModifierRegistrationKind)
    code.op(WasmOpcode.i64Eq)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(propertyModifierRegistrationKind)
    code.op(WasmOpcode.i64Eq)
    code.op(WasmOpcode.i32Or)
    code.openIf()
    result(&code)
    code.op(WasmOpcode.return)
    code.end()
    emitEndReglistLoop(&code, entryLocal: entry)
    code.end()
  }

  private static func emitKCallableBoxResult(
    _ code: inout WasmCode, ctx: WasmModuleContext, missing: Int64,
    result: (inout WasmCode) -> Void
  ) {
    // The three explicit box carriers have distinct extents. A source
    // nominal implementation and an untagged function value are neither.
    emitBoxReceiverGuard(
      &code, ctx: ctx, typeIDs: [L.kpropertyStubTypeID, L.kfunctionTypeID, L.kconstructorTypeID],
      minimumWords: 4
    ) { code in
      code.i64Const(missing)
      code.op(WasmOpcode.return)
    }
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kpropertyStubTypeID)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    result(&code)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kfunctionTypeID)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.kfunctionTypeID, minimumWords: 8, missing: missing)
    result(&code)
    code.op(WasmOpcode.return)
    code.end()
    emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.kconstructorTypeID, minimumWords: 11, missing: missing)
    result(&code)
  }

  static func emitKCallableRuntimePredicateBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    emitKCallableTagResult(&code, ctx: ctx, entry: 1) { $0.i64Const(1) }
    emitKCallableBoxResult(&code, ctx: ctx, missing: 0) { $0.i64Const(1) }
  }

  static func emitKCallableNameBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    // Native tagged metadata takes priority over physical box fields.
    emitKCallableTagResult(&code, ctx: ctx, entry: 1) { code in
      emitLoadAt(&code, baseLocal: 1, byteOffset: 40)
    }
    emitKCallableBoxResult(&code, ctx: ctx, missing: L.nullSentinel) { code in
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    }
  }

  static func emitKFunctionModifierFlagBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, mask: Int64
  ) {
    let entry = 1
    // Explicit KFunction boxes have priority over reference metadata.
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64GeU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(48)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64LeU)
    code.op(WasmOpcode.i32And)
    code.openIf()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kfunctionTypeID)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    emitLoadAt(&code, baseLocal: 0, byteOffset: 40)
    code.i64Const(mask)
    code.op(WasmOpcode.i64And)
    code.i64Truthy()
    code.i64ExtendFromComparison()
    code.op(WasmOpcode.return)
    code.end()
    code.end()

    code.localGet(0)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
    code.localTee(entry)
    code.op(WasmOpcode.i64Eqz)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: L.regHeadOffset)
    code.localSet(entry)
    emitBeginReglistLoop(&code, entryLocal: entry)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(propertyModifierRegistrationKind)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(functionModifierRegistrationKind)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    code.i64Const(mask)
    code.op(WasmOpcode.i64And)
    code.i64Truthy()
    code.i64ExtendFromComparison()
    code.op(WasmOpcode.return)
    code.end()
    emitEndReglistLoop(&code, entryLocal: entry)
    code.i64Const(0)
  }
}
