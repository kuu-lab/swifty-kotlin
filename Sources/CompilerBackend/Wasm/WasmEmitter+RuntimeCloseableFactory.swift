import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static let closeableFunctionOffset: Int64 = 16
    private static let closeableClosureOffset: Int64 = 24
    private static let autoCloseableFactoryType = "kotlin.internal.AutoCloseableFactory"
    private static let closeableFactoryType = "kotlin.internal.CloseableFactory"

    static func emitCloseableFactoryBody(_ code: inout WasmCode, ctx: WasmModuleContext, closeable: Bool) {
        let object = 2
        let type = closeable ? closeableFactoryType : autoCloseableFactoryType
        var interfaces = ["kotlin.AutoCloseable", "java.lang.AutoCloseable"]
        if closeable { interfaces += ["kotlin.io.Closeable", "java.io.Closeable"] }
        code.i64Const(4)
        code.i64Const(stableNominalTypeID(type))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(object)
        emitStoreAt(&code, baseLocal: object, byteOffset: closeableFunctionOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: object, byteOffset: closeableClosureOffset, valueLocal: 1)
        code.localGet(object)
        code.i64Const(0)
        code.i64Const(0)
        code.i64Const(Int64(ctx.module.tableSlot(forFunction: ctx.emittedHelperIndex(
            for: "$__kk_wasm_factory_close", argumentCount: 1
        ))))
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
        code.op(WasmOpcode.drop)
        for interface in interfaces {
            code.i64Const(stableNominalTypeID(type))
            code.i64Const(stableNominalTypeID(interface))
            emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
            code.op(WasmOpcode.drop)
            code.localGet(object)
            code.i64Const(stableNominalTypeID(interface))
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
            code.op(WasmOpcode.drop)
        }
        code.localGet(object)
    }

    static func emitCloseableFactoryCloseBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let fn = 1
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.i64Const(32)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID(autoCloseableFactoryType))
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(stableNominalTypeID(closeableFactoryType))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()

        emitLoadAt(&code, baseLocal: 0, byteOffset: closeableFunctionOffset)
        code.localTee(fn)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(fn)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Invalid function value")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_throwable_new_message")
        code.end()

        // The source ABI supplies a closure-first funcref index and environment.
        // The existing Function0 dispatcher also supports a wrapped callable
        // when one arrives through the legacy bridge.
        code.localGet(fn)
        code.i64Const(L.dataStart)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: closeableClosureOffset)
        code.localGet(fn)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
        code.op(WasmOpcode.drop)
        code.elseBranch()
        code.localGet(fn)
        emitHelperCall(&code, ctx: ctx, "kk_function_invoke_0", 1)
        code.op(WasmOpcode.drop)
        code.end()
        // close() returns Unit; a callback failure stays in the thrown channel.
        // Do not latch a "closed" bit: every factory close invokes its action.
        code.i64Const(0)
    }
}
