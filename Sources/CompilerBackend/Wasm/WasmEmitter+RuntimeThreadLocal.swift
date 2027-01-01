import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    /// Current JS/WASI modules have private linear memory and one execution
    /// thread. A ThreadLocal handle stores one independent value in that
    /// instance. Presence must be separate from payload: Kotlin caches null.
    static func emitThreadLocalNewBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(4)
        code.i64Const(L.threadLocalBoxTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: L.nullSentinel)
        code.localGet(0)
    }

    static func emitThreadLocalAccessBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String
    ) {
        let missing = name == "__kk_thread_local_value" ? L.nullSentinel : 0
        // As on Native, unknown handles have no value, and writes/removes
        // are no-ops. Never load fields from unrelated object kinds.
        emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.threadLocalBoxTypeID, minimumWords: 4, missing: missing)
        switch name {
        case "__kk_thread_local_has_value":
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case "__kk_thread_local_value":
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.i64Truthy()
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.elseBranch()
            code.i64Const(L.nullSentinel)
            code.end()
        case "__kk_thread_local_store":
            emitStoreAt(&code, baseLocal: 0, byteOffset: 24, valueLocal: 1)
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 1)
            code.i64Const(0)
        case "__kk_thread_local_remove":
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 16, value: 0)
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 24, value: L.nullSentinel)
            code.i64Const(0)
        default:
            preconditionFailure("Unknown ThreadLocal access helper")
        }
    }
}
