import CompilerCore

extension WasmRuntimeHelpers {
    // These handles currently support only the synchronous, non-waiting
    // operations. Suspend lock entry points stay unresolved until Wasm has
    // real cancellation and waiter delivery; there is no fake acquisition.
    static func emitMutexNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(4)
        code.i64Const(L.mutexBoxTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: 0)
        code.localGet(0)
    }

    static func emitMutexAccessBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        // Like the Native opaque handle adapters, never treat a foreign or
        // invalid receiver as an unlocked mutex.
        emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.mutexBoxTypeID, minimumWords: 4, missing: nil)
        let hasOwner = name == "__kk_mutex_holdsLock" || name == "__kk_mutex_tryLock_owner"
            || name == "__kk_mutex_unlock_owner"
        if hasOwner {
            emitIsNullish(&code, local: 1)
            code.openIf()
            code.i64Const(0)
            code.localSet(1)
            code.end()
        }
        func illegalState(_ message: String, _ code: inout WasmCode) {
            emitLiteralString(&code, ctx: ctx, message)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
        }
        switch name {
        case "__kk_mutex_isLocked":
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case "__kk_mutex_holdsLock":
            code.localGet(1)
            code.op(WasmOpcode.i64Eqz)
            code.returnIf(0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.i64Truthy()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.i64ExtendFromComparison()
        case "__kk_mutex_tryLock", "__kk_mutex_tryLock_owner":
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.i64Truthy()
            code.openIf()
            if hasOwner {
                code.localGet(1)
                code.i64Truthy()
                emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
                code.localGet(1)
                code.op(WasmOpcode.i64Eq)
                code.op(WasmOpcode.i32And)
                code.openIf()
                illegalState("This mutex is already locked by the specified owner", &code)
                code.end()
            }
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 1)
            if hasOwner {
                emitStoreAt(&code, baseLocal: 0, byteOffset: 24, valueLocal: 1)
            } else {
                emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: 0)
            }
            code.i64Const(1)
        case "kk_mutex_unlock", "__kk_mutex_unlock_owner":
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            illegalState("This mutex is not locked", &code)
            code.end()
            if hasOwner {
                code.localGet(1)
                code.i64Truthy()
                emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
                code.localGet(1)
                code.op(WasmOpcode.i64Ne)
                code.op(WasmOpcode.i32And)
                code.openIf()
                illegalState("This mutex is locked by a different owner", &code)
                code.end()
            }
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 0)
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: 0)
            code.i64Const(0)
        default:
            preconditionFailure("Unknown synchronous Mutex helper")
        }
    }
}
