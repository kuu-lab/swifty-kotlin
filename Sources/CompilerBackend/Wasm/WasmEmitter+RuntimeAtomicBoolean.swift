import CompilerCore

extension WasmRuntimeHelpers {
  // WasmJS/WASI currently use private, non-shared memory. Keep Boolean
  // atomics in a dedicated box, not a raw integer or an unrelated object.
  private static let atomicBooleanBoxTypeID: Int64 = -9_037

  static func emitAtomicBooleanNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    code.i64Const(3)
    code.i64Const(atomicBooleanBoxTypeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(1)
    emitAddress(&code, baseLocal: 1, byteOffset: 16)
    code.localGet(0)
    code.i64Truthy()
    code.op(WasmOpcode.i64ExtendI32U)
    code.i64Store(offset: 0)
    code.localGet(1)
  }

  static func emitAtomicBooleanAccessBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String, argumentCount: Int
  ) {
    // Native returns zero for an absent receiver or a different box kind.
    code.globalGet(ctx.heapGlobal)
    code.op(WasmOpcode.i64Eqz)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64LtU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(24)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64GtU)
    code.op(WasmOpcode.i32Or)
    code.localGet(0)
    code.i64Const(7)
    code.op(WasmOpcode.i64And)
    code.i64Truthy()
    code.op(WasmOpcode.i32Or)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(atomicBooleanBoxTypeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
    code.i64Const(3)
    code.op(WasmOpcode.i64LtU)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()

    func store(_ value: Int) {
      emitAddress(&code, baseLocal: 0, byteOffset: 16)
      code.localGet(value)
      code.i64Truthy()
      code.op(WasmOpcode.i64ExtendI32U)
      code.i64Store(offset: 0)
    }
    switch name {
    case "__kk_atomic_bool_load":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_atomic_bool_store":
      store(1)
      code.i64Const(0)
    case "__kk_atomic_bool_exchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localSet(argumentCount)
      store(1)
      code.localGet(argumentCount)
    case "__kk_atomic_bool_compareAndExchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localTee(argumentCount)
      code.localGet(1)
      code.i64Truthy()
      code.op(WasmOpcode.i64ExtendI32U)
      code.op(WasmOpcode.i64Eq)
      code.openIf()
      store(2)
      code.end()
      code.localGet(argumentCount)
    default:
      preconditionFailure("Unknown AtomicBoolean helper")
    }
  }
}
