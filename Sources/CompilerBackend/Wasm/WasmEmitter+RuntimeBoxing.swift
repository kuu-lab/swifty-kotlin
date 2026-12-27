import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitNumericBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        nullable: Bool
    ) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(typeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        code.end()
        if nullable {
            code.localGet(0)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(24)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(1)
        emitStoreAtConst(&code, baseLocal: 1, byteOffset: L.typeIDOffset, value: typeID)
        emitStoreAt(&code, baseLocal: 1, byteOffset: 16, valueLocal: 0)
        code.localGet(1)
    }

    static func emitNumericUnboxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64
    ) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(typeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.elseBranch()
        code.localGet(0)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

    static func emitNonNullSentinelBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64
    ) {
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Ne)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        emitNumericBoxBody(&code, ctx: ctx, typeID: typeID, nullable: false)
        code.end()
    }

    private static func emitValueClassBoxAllocation(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.i64Const(32)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.typeIDOffset, valueLocal: 1)
        emitStoreAtConst(
            &code, baseLocal: 2, byteOffset: L.valueClassBoxMarkerOffset,
            value: L.valueClassBoxMarker
        )
        emitStoreAt(
            &code, baseLocal: 2, byteOffset: L.valueClassBoxPayloadOffset,
            valueLocal: 0
        )
        code.localGet(2)
    }

    static func emitValueClassTagBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        code.localGet(0)
        code.elseBranch()
        emitValueClassBoxAllocation(&code, ctx: ctx)
        code.end()
        code.elseBranch()
        emitValueClassBoxAllocation(&code, ctx: ctx)
        code.end()
        code.end()
    }

    static func emitValueClassPayloadTagBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(1)
        code.localSet(0)
        code.localGet(2)
        code.localSet(1)
        emitValueClassBoxBody(&code, ctx: ctx)
    }

    static func emitValueClassBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitValueClassBoxAllocation(&code, ctx: ctx)
    }

    static func emitValueClassUnboxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxPayloadOffset)
        code.elseBranch()
        code.localGet(0)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

    static func emitFpEqualsBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String
    ) {
        let isFloat = name.contains("float")
        let unbox = isFloat ? "__kk_wasm_unbox_float" : "__kk_wasm_unbox_double"
        if name.contains("nullable") {
            code.localGet(0)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(1)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(0)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(1)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(0)
        code.call(ctx.emittedHelperIndex(for: unbox, argumentCount: 1))
        code.localSet(2)
        code.localGet(1)
        code.call(ctx.emittedHelperIndex(for: unbox, argumentCount: 1))
        code.localSet(3)
        // These helpers implement structural equality (e.g. data class
        // properties), not the ordinary IEEE comparison operators.
        // Equal bits include the same signed zero; distinct NaN payloads
        // are also equal. Float values occupy the low 32 bits.
        for local in [2, 3] {
            code.localGet(local)
            if isFloat { code.op(WasmOpcode.i32WrapI64) }
        }
        code.op(isFloat ? WasmOpcode.i32Eq : WasmOpcode.i64Eq)
        for local in [2, 3] {
            code.localGet(local)
            code.bitsToFloatingPoint(isFloat: isFloat)
            code.localGet(local)
            code.bitsToFloatingPoint(isFloat: isFloat)
            code.op(isFloat ? WasmOpcode.f32Ne : WasmOpcode.f64Ne)
        }
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32Or)
        code.i64ExtendFromComparison()
    }
}
