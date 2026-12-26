import CompilerCore
import Foundation

extension WasmRuntimeHelpers {
  // Shared record layout: reglist_add prepends the entries. Keep the
  // original registration order when materializing the independent list.
  private static func emitIsClassListRecord(_ code: inout WasmCode, entry: Int, sealed: Bool) {
    emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
    code.i64Const(sealed ? 3 : 4)
    code.op(WasmOpcode.i64Eq)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
    code.i64Const(2)
    code.op(WasmOpcode.i64Eq)
    code.op(WasmOpcode.i32And)
    if !sealed {
      emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
      code.i64Const(0)
      code.op(WasmOpcode.i64Ne)
      code.op(WasmOpcode.i32And)
    }
  }

  static func emitRegisterKClassListEntryBody(
    _ code: inout WasmCode, ctx: WasmModuleContext, sealed: Bool
  ) {
    let record = 3
    let entry = 4
    if sealed {
      // The native sealed registration interns the subclass eagerly. Keep
      // that observable cache ordering, even on a repeated registration.
      code.localGet(1)
      code.localGet(2)
      emitHelperCall(&code, ctx: ctx, "__kk_kclass_create", 2)
      code.op(WasmOpcode.drop)
    } else {
      // Native ignores zero nested tokens; the first name for an
      // owner/token pair wins.
      code.localGet(1)
      code.op(WasmOpcode.i64Eqz)
      code.openIf()
      code.i64Const(0)
      code.op(WasmOpcode.return)
      code.end()
    }
    code.localGet(0)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record", 1)
    code.localSet(record)
    emitLoadAt(&code, baseLocal: record, byteOffset: L.regHeadOffset)
    code.localSet(entry)
    code.openBlock()
    code.openLoop()
    code.localGet(entry)
    code.op(WasmOpcode.i64Eqz)
    code.brIf(1)
    emitIsClassListRecord(&code, entry: entry, sealed: sealed)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    code.localGet(1)
    code.op(WasmOpcode.i64Eq)
    code.op(WasmOpcode.i32And)
    code.openIf()
    code.i64Const(0)
    code.op(WasmOpcode.return)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 96)
    code.localSet(entry)
    code.br(0)
    code.end()
    code.end()
    code.localGet(record)
    code.i64Const(sealed ? 3 : 4)
    code.i64Const(2)
    code.localGet(1)
    code.localGet(2)
    for _ in 0..<6 { code.i64Const(0) }
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_reglist_add", 11)
    code.op(WasmOpcode.drop)
    code.i64Const(0)
  }

  static func emitKClassListBody(_ code: inout WasmCode, ctx: WasmModuleContext, sealed: Bool) {
    let head = 1
    let entry = 2
    let count = 3
    let array = 4
    let index = 5
    let result = 6
    // An absent/invalid KClass produces an empty list, never a zero stub.
    code.i64Const(0)
    code.localSet(head)
    code.localGet(0)
    code.globalGet(ctx.dataEndGlobal)
    code.i64Const(16)
    code.op(WasmOpcode.i64Add)
    code.op(WasmOpcode.i64GeU)
    code.localGet(0)
    code.globalGet(ctx.heapGlobal)
    code.i64Const(88)
    code.op(WasmOpcode.i64Sub)
    code.op(WasmOpcode.i64LeU)
    code.op(WasmOpcode.i32And)
    code.openIf()
    emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
    code.i64Const(L.kclassTypeID)
    code.op(WasmOpcode.i64Eq)
    code.openIf()
    emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
    code.localTee(entry)
    code.i64Truthy()
    code.openIf()
    emitLoadAt(&code, baseLocal: entry, byteOffset: L.regHeadOffset)
    code.localSet(head)
    code.end()
    code.end()
    code.end()

    if sealed {
      // Unlike nestedClasses, sealedSubclasses requires current sealed
      // class metadata. Use the newest complete kind-1 row, exactly like
      // register_metadata's last-write-wins registry, not any old sealed bit.
      code.localGet(head)
      code.localSet(entry)
      code.i64Const(0)
      code.localSet(index)
      code.openBlock()
      code.openLoop()
      code.localGet(entry)
      code.op(WasmOpcode.i64Eqz)
      code.brIf(1)
      emitLoadAt(&code, baseLocal: entry, byteOffset: 16)
      code.i64Const(1)
      code.op(WasmOpcode.i64Eq)
      emitLoadAt(&code, baseLocal: entry, byteOffset: 24)
      code.i64Const(7)
      code.op(WasmOpcode.i64Eq)
      code.op(WasmOpcode.i32And)
      code.openIf()
      emitLoadAt(&code, baseLocal: entry, byteOffset: 56)
      code.i64Const(2)
      code.op(WasmOpcode.i64And)
      code.localSet(index)
      code.br(2)
      code.end()
      emitLoadAt(&code, baseLocal: entry, byteOffset: 96)
      code.localSet(entry)
      code.br(0)
      code.end()
      code.end()
      code.localGet(index)
      code.op(WasmOpcode.i64Eqz)
      code.openIf()
      code.i64Const(0)
      code.localSet(head)
      code.end()
    }

    // Count the registered class relations, then fill the exact array
    // from the end while walking newest-to-oldest. Unrelated metadata
    // has no effect on either ordering or list size.
    code.i64Const(0)
    code.localSet(count)
    code.localGet(head)
    code.localSet(entry)
    code.openBlock()
    code.openLoop()
    code.localGet(entry)
    code.op(WasmOpcode.i64Eqz)
    code.brIf(1)
    emitIsClassListRecord(&code, entry: entry, sealed: sealed)
    code.openIf()
    code.localGet(count)
    code.i64Const(1)
    code.op(WasmOpcode.i64Add)
    code.localSet(count)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 96)
    code.localSet(entry)
    code.br(0)
    code.end()
    code.end()
    code.localGet(count)
    emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
    code.localSet(array)
    code.localGet(count)
    code.localSet(index)
    code.localGet(head)
    code.localSet(entry)
    code.openBlock()
    code.openLoop()
    code.localGet(entry)
    code.op(WasmOpcode.i64Eqz)
    code.brIf(1)
    emitIsClassListRecord(&code, entry: entry, sealed: sealed)
    code.openIf()
    code.localGet(index)
    code.i64Const(1)
    code.op(WasmOpcode.i64Sub)
    code.localSet(index)
    code.localGet(array)
    code.localGet(index)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 32)
    emitLoadAt(&code, baseLocal: entry, byteOffset: 40)
    emitHelperCall(&code, ctx: ctx, "__kk_kclass_create", 2)
    emitHelperCall(&code, ctx: ctx, "kk_array_set", 3)
    code.op(WasmOpcode.drop)
    code.end()
    emitLoadAt(&code, baseLocal: entry, byteOffset: 96)
    code.localSet(entry)
    code.br(0)
    code.end()
    code.end()
    // Native returns a fresh, mutable RuntimeListBox (not a registry
    // view). Reuse the ordinary list storage/itables, then clear the
    // listOf read-only bit on this independent snapshot.
    code.localGet(array)
    code.localGet(count)
    emitHelperCall(&code, ctx: ctx, "__kk_list_of", 2)
    code.localSet(result)
    emitStoreAtConst(&code, baseLocal: result, byteOffset: L.listFlagsOffset, value: 0)
    code.localGet(result)
  }
}
