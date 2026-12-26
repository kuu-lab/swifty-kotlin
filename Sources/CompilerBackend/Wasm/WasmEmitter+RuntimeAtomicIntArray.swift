import CompilerCore

extension WasmRuntimeHelpers {
  // Current Wasm memories are private. A separate tag and array length
  // (header layoutWords minus 2) preserve typed indexed storage.
  enum AtomicArrayWord {
    case int32
    case int64
    case reference

    var typeID: Int64 {
      switch self {
      case .int32: -9_040
      case .int64: -9_041
      case .reference: -9_043
      }
    }

    func normalize(_ code: inout WasmCode) {
      if self == .int32 {
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
      }
    }

    func add(_ code: inout WasmCode, argumentLocal: Int) {
      switch self {
      case .int32:
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(argumentLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.op(WasmOpcode.i64ExtendI32S)
      case .int64:
        code.localGet(argumentLocal)
        code.op(WasmOpcode.i64Add)
      case .reference:
        preconditionFailure("Reference cells do not support numeric addition")
      }
    }
  }

  static func emitAtomicArrayNewBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, word: AtomicArrayWord
  ) {
    let box = 1
    // The Native raw factory clamps negative sizes to zero.
    code.localGet(0)
    code.i64Const(0)
    code.op(WasmOpcode.i64LtS)
    code.openIf()
    code.i64Const(0)
    code.localSet(0)
    code.end()
    // Keep allocation arithmetic within wasm32; no truncated addresses.
    code.localGet(0)
    code.i64Const(536_870_908)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.op(WasmOpcode.unreachable)
    code.end()
    code.globalGet(ctx.heapGlobal)
    code.op(WasmOpcode.i64Eqz)
    code.openIf(result: .i64)
    code.globalGet(ctx.dataEndGlobal)
    code.elseBranch()
    code.globalGet(ctx.heapGlobal)
    code.end()
    code.localGet(0)
    code.i64Const(8)
    code.op(WasmOpcode.i64Mul)
    code.i64Const(32)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64Add)
    code.i64Const(4_294_967_295)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.op(WasmOpcode.unreachable)
    code.end()
    code.localGet(0)
    code.i64Const(2)
    code.op(WasmOpcode.i64Add)
    code.i64Const(word.typeID)
    emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
    code.localSet(box)
    // Explicitly initialize cell bytes and ensure allocation failure traps
    // rather than exposing a handle to unavailable memory.
    emitAddress(&code, baseLocal: box, byteOffset: 16)
    code.i32Const(0)
    code.localGet(0)
    code.op(WasmOpcode.i32WrapI64)
    code.i32Const(8)
    code.op(WasmOpcode.i32Mul)
    code.op(WasmOpcode.truncSatPrefix)
    code.u(WasmOpcode.memoryFillSubopcode)
    code.u(0)
    if word == .reference {
      // Unlike primitive cells, fresh generic cells are Kotlin null,
      // not numeric zero. The previous fill validates the allocated extent.
      let index = 2
      code.i64Const(0)
      code.localSet(index)
      code.openBlock()
      code.openLoop()
      code.localGet(index)
      code.localGet(0)
      code.op(WasmOpcode.i64GeU)
      code.brIf(1)
      code.localGet(box)
      code.localGet(index)
      code.i64Const(8)
      code.op(WasmOpcode.i64Mul)
      code.op(WasmOpcode.i64Add)
      code.i64Const(16)
      code.op(WasmOpcode.i64Add)
      code.op(WasmOpcode.i32WrapI64)
      code.i64Const(L.nullSentinel)
      code.i64Store(offset: 0)
      code.localGet(index)
      code.i64Const(1)
      code.op(WasmOpcode.i64Add)
      code.localSet(index)
      code.br(0)
      code.end()
      code.end()
    }
    code.localGet(box)
  }

  /// Legacy factory snapshots existing generic Array<T> storage; the
  /// source and atomic destination are independent even for identical handles.
  static func emitAtomicReferenceArrayOfBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
    let count = 1
    let result = 2

    func returnEmpty() {
      code.i64Const(0)
      emitHelperCall(&code, ctx: ctx, "kk_atomic_ref_array_new", 1)
      code.op(WasmOpcode.return)
    }

    code.globalGet(ctx.heapGlobal)
    code.op(WasmOpcode.i64Eqz)
    code.openIf()
    returnEmpty()
    code.end()
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64LtU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.op(WasmOpcode.i64GtU)
    code.op(WasmOpcode.i32Or)
    code.localGet(0)
    code.i64Const(7)
    code.op(WasmOpcode.i64And)
    code.i64Truthy()
    code.op(WasmOpcode.i32Or)
    code.openIf()
    returnEmpty()
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.localTee(count)
    code.i64Const(L.arrayTypeID)
    code.op(WasmOpcode.i64Ne)
    code.localGet(count)
    code.i64Const(stableNominalTypeID("kotlin.Array"))
    code.op(WasmOpcode.i64Ne)
    code.op(WasmOpcode.i32And)
    code.openIf()
    returnEmpty()
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
    code.localTee(count)
    code.globalGet(ctx.heapGlobal)
    code.localGet(0)
    code.op(WasmOpcode.i64Sub)
    code.i64Const(3)
    code.op(WasmOpcode.i64ShrU)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    returnEmpty()
    code.end()

    code.localGet(count)
    emitHelperCall(&code, ctx: ctx, "kk_atomic_ref_array_new", 1)
    code.localSet(result)
    emitAddress(&code, baseLocal: result, byteOffset: 16)
    code.localGet(0)
    code.op(WasmOpcode.i32WrapI64)
    code.localGet(count)
    code.op(WasmOpcode.i32WrapI64)
    code.i32Const(8)
    code.op(WasmOpcode.i32Mul)
    code.op(WasmOpcode.truncSatPrefix)
    code.u(WasmOpcode.memoryCopySubopcode)
    code.u(0)
    code.u(0)
    code.localGet(result)
  }

  static func emitAtomicArrayAccessBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, name: String, argumentCount: Int,
    word: AtomicArrayWord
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
    code.i64Const(16)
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
    code.i64Const(word.typeID)
    code.op(WasmOpcode.i64Ne)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
    code.i64Const(2)
    code.op(WasmOpcode.i64LtU)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()

    let cell = argumentCount
    let old = argumentCount + 1
    let updated = argumentCount + 2
    // Bound the entire logical extent, not just the selected index.
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
    code.localTee(cell)
    code.i64Const(536_870_910)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    code.localGet(cell)
    code.i64Const(8)
    code.op(WasmOpcode.i64Mul)
    code.localGet(0)
    code.op(WasmOpcode.i64Add)
    code.globalGet(ctx.heapGlobal)
    code.op(WasmOpcode.i64GtU)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    code.localGet(cell)
    code.i64Const(2)
    code.op(WasmOpcode.i64Sub)
    code.localSet(cell)
    if name == "kk_atomic_int_array_size" || name == "kk_atomic_long_array_size"
      || name == "kk_atomic_ref_array_size"
    {
      code.localGet(cell)
      return
    }
    code.localGet(1)
    code.localGet(cell)
    code.op(WasmOpcode.i64GeU)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    code.localGet(0)
    code.localGet(1)
    code.i64Const(8)
    code.op(WasmOpcode.i64Mul)
    code.op(WasmOpcode.i64Add)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.localSet(cell)

    func narrow(_ value: Int) {
      code.localGet(value)
      word.normalize(&code)
    }
    func load() {
      emitLoadAt(&code, baseLocal: cell, byteOffset: 0)
    }
    func store(_ value: Int) {
      emitAddress(&code, baseLocal: cell, byteOffset: 0)
      narrow(value)
      code.i64Store(offset: 0)
    }
    switch name {
    case "__kk_atomic_int_array_load", "__kk_atomic_long_array_load", "kk_atomic_ref_array_loadAt":
      load()
    case "__kk_atomic_int_array_store", "__kk_atomic_long_array_store",
      "kk_atomic_ref_array_storeAt":
      store(2)
      code.i64Const(0)
    case "__kk_atomic_int_array_exchange", "__kk_atomic_long_array_exchange",
      "kk_atomic_ref_array_exchangeAt":
      load()
      code.localSet(old)
      store(2)
      code.localGet(old)
    case "__kk_atomic_int_array_compareAndExchange", "__kk_atomic_long_array_compareAndExchange":
      load()
      code.localTee(old)
      narrow(2)
      code.op(WasmOpcode.i64Eq)
      code.openIf()
      store(3)
      code.end()
      code.localGet(old)
    case "__kk_atomic_int_array_fetchAndAdd", "__kk_atomic_long_array_fetchAndAdd",
      "__kk_atomic_int_array_addAndFetch", "__kk_atomic_long_array_addAndFetch":
      load()
      code.localTee(old)
      word.add(&code, argumentLocal: 2)
      code.localSet(updated)
      store(updated)
      code.localGet(
        name == "__kk_atomic_int_array_fetchAndAdd" || name == "__kk_atomic_long_array_fetchAndAdd"
          ? old : updated)
    default:
      preconditionFailure("Unknown atomic integral array helper")
    }
  }
}
