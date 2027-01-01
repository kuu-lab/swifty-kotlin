import CompilerCore

extension WasmRuntimeHelpers {
    // Only the non-waiting handle operations are implemented here. In
    // particular kk_semaphore_acquire needs a continuation/waiter contract
    // and must remain an explicit unsupported callee, not a fake success.
    static func emitSemaphoreNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        // Raw Native creation accepts zero, whereas the public Kotlin
        // factory requires positive permits before calling the bridge.
        // The raw argument is a signed Kotlin Int, not a heap address.
        code.localGet(0)
        code.i64Const(Int64(Int32.max))
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.i64Const(4)
        code.i64Const(L.semaphoreBoxTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(1)
        emitStoreAt(&code, baseLocal: 1, byteOffset: 16, valueLocal: 0)
        emitStoreAt(&code, baseLocal: 1, byteOffset: 24, valueLocal: 0)
        code.localGet(1)
    }

    static func emitSemaphoreAccessBody(_ code: inout WasmCode, ctx: WasmModuleContext, name: String) {
        emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.semaphoreBoxTypeID, minimumWords: 4, missing: nil)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(1)
        switch name {
        case "__kk_semaphore_availablePermits":
            code.localGet(1)
        case "__kk_semaphore_tryAcquire":
            code.localGet(1)
            code.op(WasmOpcode.i64Eqz)
            code.returnIf(0)
            code.localGet(1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(1)
            emitStoreAt(&code, baseLocal: 0, byteOffset: 16, valueLocal: 1)
            code.i64Const(1)
        case "kk_semaphore_release":
            code.localGet(1)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "The number of released permits cannot be greater than ")
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.i64Const(14) // raw signed Kotlin Int
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
            code.end()
            code.localGet(1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(1)
            emitStoreAt(&code, baseLocal: 0, byteOffset: 16, valueLocal: 1)
            code.i64Const(0)
        default:
            preconditionFailure("Unknown synchronous Semaphore helper")
        }
    }
}
