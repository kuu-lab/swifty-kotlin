import CompilerCore

extension WasmRuntimeHelpers {
  // Keep the erased reference carrier unchanged: null, a raw scalar
  // or a boxed/object handle must round-trip without reinterpretation.
  // WasmJS/WASI currently use private, non-shared memory.
  private static let atomicReferenceBoxTypeID: Int64 = -9_042

  static func emitAtomicReferenceNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    code.i64Const(3)
    code.i64Const(atomicReferenceBoxTypeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(1)
    emitAddress(&code, baseLocal: 1, byteOffset: 16)
    code.localGet(0)
    code.i64Store(offset: 0)
    code.localGet(1)
  }

  static func emitAtomicReferenceAccessBody(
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
    code.i64Const(atomicReferenceBoxTypeID)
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
    switch name {
    case "__kk_atomic_ref_load":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    case "__kk_atomic_ref_store":
      store(1)
      code.i64Const(0)
    case "__kk_atomic_ref_exchange":
      emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
      code.localSet(argumentCount)
      store(1)
      code.localGet(argumentCount)
    default:
      preconditionFailure("Unknown AtomicReference helper")
    }
  }
}
