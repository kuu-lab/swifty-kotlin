import CompilerCore

extension WasmRuntimeHelpers {
  // WasmJS/WASI currently use private, non-shared memory. Keep Int
  // atomics in a dedicated box, not a raw integer or an unrelated object.
  private static let atomicIntBoxTypeID: Int64 = -9_038

  static func emitAtomicIntNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    code.i64Const(3)
    code.i64Const(atomicIntBoxTypeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(1)
    emitAddress(&code, baseLocal: 1, byteOffset: 16)
    code.localGet(0)
    code.op(WasmOpcode.i32WrapI64)
    code.op(WasmOpcode.i64ExtendI32S)
    code.i64Store(offset: 0)
    code.localGet(1)
  }

  static func emitAtomicIntAccessBody(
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
    code.i64Const(atomicIntBoxTypeID)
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

    func narrow(_ value: Int) {
      code.localGet(value)
      code.op(WasmOpcode.i32WrapI64)
      code.op(WasmOpcode.i64ExtendI32S)
    }
    func store(_ value: Int) {
      emitAddress(&code, baseLocal: 0, byteOffset: 16)
      narrow(value)
      code.i64Store(offset: 0)
    }
    let old = argumentCount
    let updated = argumentCount + 1
    switch name {
    case "__kk_atomic_int_load":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_atomic_int_store":
      store(1)
      code.i64Const(0)
    case "__kk_atomic_int_exchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localSet(old)
      store(1)
      code.localGet(old)
    case "kk_atomic_int_compareAndSet", "__kk_atomic_int_compareAndExchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localTee(old)
      narrow(1)
      code.op(WasmOpcode.i64Eq)
      code.op(WasmOpcode.i64ExtendI32U)
      code.localTee(updated)
      code.i64Truthy()
      code.openIf()
      store(2)
      code.end()
      code.localGet(name == "kk_atomic_int_compareAndSet" ? updated : old)
    case "__kk_atomic_int_fetchAndAdd", "__kk_atomic_int_addAndFetch",
      "__kk_atomic_int_fetchAndIncrement", "__kk_atomic_int_fetchAndDecrement",
      "__kk_atomic_int_incrementAndFetch", "__kk_atomic_int_decrementAndFetch":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localTee(old)
      code.op(WasmOpcode.i32WrapI64)
      if argumentCount == 2 {
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
      } else {
        code.i32Const(
          name == "__kk_atomic_int_fetchAndDecrement" || name == "__kk_atomic_int_decrementAndFetch"
            ? -1 : 1)
      }
      code.op(WasmOpcode.i32Add)
      code.op(WasmOpcode.i64ExtendI32S)
      code.localSet(updated)
      store(updated)
      code.localGet(
        name == "__kk_atomic_int_fetchAndAdd" || name == "__kk_atomic_int_fetchAndIncrement"
          || name == "__kk_atomic_int_fetchAndDecrement" ? old : updated)
    default:
      preconditionFailure("Unknown AtomicInt helper")
    }
  }
}
