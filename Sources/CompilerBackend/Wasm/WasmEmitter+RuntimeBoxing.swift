import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    /// Leaves the unsigned heap-range and alignment predicate on the stack.
    static func emitIsHeapObject(_ code: inout WasmCode, ctx: WasmModuleContext, valueLocal: Int) {
        code.localGet(valueLocal)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(valueLocal)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.localGet(valueLocal)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
    }

    // KIR uses the same unbox_int for these five kinds and for concrete
    // Int results. A wasm32 address is itself a legal concrete integer.
    // Tag the reference above bit 31, retaining a real allocation for ===.
    // Loads use the low wasm32 address after the reference is validated.
    private static let narrowBoxTag: Int64 = 0x4B4B_4E42_0000_0000

    static let narrowBoxes: [(helper: String, name: String, base: Int64, tag: Int64, width: Int64)] = [
        ("__kk_wasm_box_uint", "kotlin.UInt", 7, 9, 32),
        ("__kk_wasm_box_ubyte", "kotlin.UByte", 9, 10, 8),
        ("__kk_wasm_box_ushort", "kotlin.UShort", 10, 11, 16),
        ("__kk_wasm_box_byte", "kotlin.Byte", 16, 12, 8),
        ("__kk_wasm_box_short", "kotlin.Short", 17, 13, 16),
    ]

    static func emitNarrowKindBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        code.i64Const(-0x1_0000_0000)
        code.op(WasmOpcode.i64And)
        code.i64Const(narrowBoxTag)
        code.op(WasmOpcode.i64Ne)
        code.returnIf(0)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localSet(0)
        emitIsHeapObject(&code, ctx: ctx, valueLocal: 0)
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64GeU)
        code.op(WasmOpcode.i32And)
        code.localGet(0)
        code.i64Const(24)
        code.op(WasmOpcode.i64Add)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LeU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(0)
        for kind in narrowBoxes {
            code.localGet(0)
            code.i64Const(stableNominalTypeID(kind.name))
            code.op(WasmOpcode.i64Eq)
            code.returnIf(kind.base)
        }
        code.end()
        code.i64Const(0)
    }

    static func emitNarrowBoxBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, helper: String
    ) {
        guard let kind = narrowBoxes.first(where: { $0.helper == helper }) else {
            preconditionFailure("Missing Wasm integer box kind")
        }
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_narrow_kind", 1)
        code.i64Const(kind.base)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        // Byte.valueOf and Short.valueOf share signed values in
        // -128...127. Keep a separate lazy table per concrete kind so
        // repeated erasure preserves Kotlin/JVM reference identity.
        if kind.base == 16 || kind.base == 17 {
            let cache = ctx.module.addGlobal(initialValue: 0, name: "$" + helper + "_cache")
            code.localGet(0)
            code.i64Const(128)
            code.op(WasmOpcode.i64Add)
            code.localTee(2)
            code.i64Const(256)
            code.op(WasmOpcode.i64LtU)
            code.openIf()
            code.globalGet(cache)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(256 * 8)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_alloc", 1)
            code.globalSet(cache)
            code.end()
            code.globalGet(cache)
            code.localGet(2)
            code.i64Const(3)
            code.op(WasmOpcode.i64Shl)
            code.op(WasmOpcode.i64Add)
            code.localTee(2)
            code.op(WasmOpcode.i32WrapI64)
            code.i64Load(offset: 0)
            code.localTee(1)
            code.i64Truthy()
            code.openIf()
            code.localGet(1)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(2)
            code.op(WasmOpcode.i32WrapI64)
            emitNumericBoxAllocation(&code, ctx: ctx, typeID: stableNominalTypeID(kind.name))
            code.i64Const(narrowBoxTag)
            code.op(WasmOpcode.i64Or)
            code.localTee(1)
            code.i64Store(offset: 0)
            code.localGet(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitNumericBoxAllocation(&code, ctx: ctx, typeID: stableNominalTypeID(kind.name))
        code.i64Const(narrowBoxTag)
        code.op(WasmOpcode.i64Or)
    }

    static func emitNarrowUnboxBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_narrow_kind", 1)
        code.i64Truthy()
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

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
        emitNumericBoxAllocation(&code, ctx: ctx, typeID: typeID)
    }

    private static func emitNumericBoxAllocation(
        _ code: inout WasmCode, ctx: WasmModuleContext, typeID: Int64
    ) {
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
        emitIsHeapObject(&code, ctx: ctx, valueLocal: 0)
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
        emitIsHeapObject(&code, ctx: ctx, valueLocal: 0)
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
