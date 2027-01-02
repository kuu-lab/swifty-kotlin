extension WasmRuntimeHelpers {
    static func emitUuidFromLongsBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let nilObject = 2, result = 3
        let uuidType = stableNominalTypeID("kotlin.uuid.Uuid")
        let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_uuid_nil")
        code.globalGet(cached)
        code.localTee(nilObject)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(4)
        code.i64Const(uuidType)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(nilObject)
        code.i64Const(uuidType)
        code.i64Const(stableNominalTypeID("kotlin.Comparable"))
        emitHelperCall(&code, ctx: ctx, "__kk_type_register_iface", 2)
        code.op(WasmOpcode.drop)
        code.i64Const(uuidType)
        code.i64Const(stableNominalTypeID("kotlin.Any"))
        emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
        code.op(WasmOpcode.drop)
        let registrar = WasmItableRegistrar(ctx: ctx, objectLocal: nilObject)
        registrar.registerInterface(&code, "kotlin.Comparable", slot: 0)
        registrar.registerMethod(&code, 0, 0, "__kk_wasm_uuid_compare", arity: 2)
        code.localGet(nilObject)
        code.globalSet(cached)
        code.end()

        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(nilObject)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(4)
        code.i64Const(uuidType)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(result)
        for offset in [0, L.vtableSlotOffset] {
            emitAddress(&code, baseLocal: result, byteOffset: offset)
            emitLoadAt(&code, baseLocal: nilObject, byteOffset: offset)
            code.i64Store(offset: 0)
        }
        emitStoreAt(&code, baseLocal: result, byteOffset: L.uuidMostSignificantBitsOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: result, byteOffset: L.uuidLeastSignificantBitsOffset, valueLocal: 1)
        code.localGet(result)
    }

    static func emitRequireUuidLayout(_ code: inout WasmCode, receiver: Int) {
        emitLoadAt(&code, baseLocal: receiver, byteOffset: L.metaOffset)
        code.i64Const(4)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
    }

    static func emitUuidCompareBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        for receiver in [0, 1] {
            emitIsHeapObject(&code, ctx: ctx, valueLocal: receiver)
            code.op(WasmOpcode.i32Eqz)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            emitLoadAt(&code, baseLocal: receiver, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID("kotlin.uuid.Uuid"))
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            emitRequireUuidLayout(&code, receiver: receiver)
        }
        for offset in [L.uuidMostSignificantBitsOffset, L.uuidLeastSignificantBitsOffset] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64LtU)
            code.returnIf(-1)
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64GtU)
            code.returnIf(1)
        }
        code.i64Const(0)
    }
}
