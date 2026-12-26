import CompilerCore

extension WasmRuntimeHelpers {
  // WasmJS/WASI currently use private, non-shared memory. Keep Long
  // atomics in a dedicated box, not a raw integer or an unrelated object.
  private static let atomicLongBoxTypeID: Int64 = -9_039

  static func emitAtomicLongNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    code.i64Const(3)
    code.i64Const(atomicLongBoxTypeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(1)
    emitAddress(&code, baseLocal: 1, byteOffset: 16)
    code.localGet(0)
    code.i64Store(offset: 0)
    code.localGet(1)
  }

  static func emitAtomicLongAccessBody(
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
    code.i64Const(atomicLongBoxTypeID)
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
      code.i64Store(offset: 0)
    }
    let old = argumentCount
    let updated = argumentCount + 1
    switch name {
    case "__kk_atomic_long_load":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_atomic_long_store":
      store(1)
      code.i64Const(0)
    case "__kk_atomic_long_exchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localSet(old)
      store(1)
      code.localGet(old)
    case "kk_atomic_long_compareAndSet", "__kk_atomic_long_compareAndExchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localTee(old)
      code.localGet(1)
      code.op(WasmOpcode.i64Eq)
      code.op(WasmOpcode.i64ExtendI32U)
      code.localTee(updated)
      code.i64Truthy()
      code.openIf()
      store(2)
      code.end()
      code.localGet(name == "kk_atomic_long_compareAndSet" ? updated : old)
    case "__kk_atomic_long_fetchAndAdd", "__kk_atomic_long_addAndFetch",
      "__kk_atomic_long_fetchAndIncrement", "__kk_atomic_long_fetchAndDecrement",
      "__kk_atomic_long_incrementAndFetch", "__kk_atomic_long_decrementAndFetch":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localTee(old)
      if argumentCount == 2 {
        code.localGet(1)
      } else {
        code.i64Const(
          name == "__kk_atomic_long_fetchAndDecrement"
            || name == "__kk_atomic_long_decrementAndFetch"
            ? -1 : 1)
      }
      code.op(WasmOpcode.i64Add)
      code.localSet(updated)
      store(updated)
      code.localGet(
        name == "__kk_atomic_long_fetchAndAdd" || name == "__kk_atomic_long_fetchAndIncrement"
          || name == "__kk_atomic_long_fetchAndDecrement" ? old : updated)
    default:
      preconditionFailure("Unknown AtomicLong helper")
    }
  }
}
