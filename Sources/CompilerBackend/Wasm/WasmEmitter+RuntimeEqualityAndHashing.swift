import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    private static let setNominalNames = [
        "kotlin.collections.Set",
        "kotlin.collections.HashSet",
        "kotlin.collections.LinkedHashSet",
    ]
    private static let mapNominalNames = [
        "kotlin.collections.Map",
        "kotlin.collections.HashMap",
        "kotlin.collections.LinkedHashMap",
    ]

    private static func emitNominalMembership(_ code: inout WasmCode, local: Int, names: [String]) {
        for (i, fqName) in names.enumerated() {
            code.localGet(local)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            if i > 0 { code.op(WasmOpcode.i32Or) }
        }
    }

    static func emitOverrideConsult(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        keyLocal: Int,
        slotOffset: Int64,
        callArgs: [Int],
        recL: Int,
        fnL: Int
    ) {
        code.localGet(keyLocal)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_token_record_get", 1)
        code.localSet(recL)
        code.localGet(recL)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: recL, byteOffset: slotOffset)
        code.localSet(fnL)
        code.localGet(fnL)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        for arg in callArgs { code.localGet(arg) }
        code.localGet(fnL)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(callArgs.count)))
        code.op(WasmOpcode.return)
        code.end()
        code.end()
    }

    private static var structuralTupleOffsets: [(String, [Int64])] {
        [
            ("kotlin.Pair", [L.pairFirstOffset, L.pairSecondOffset]),
            ("kotlin.Triple", [L.tripleFirstOffset, L.tripleSecondOffset, L.tripleThirdOffset]),
        ]
    }

    static func emitElemEqBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        let aHeap = 2, bHeap = 3, lenL = 4, iL = 5, paL = 6
        let pbL = 10, strFlag = 9
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        // strings (literals) and heap objects alike; raw i64 values are
        // always < dataStart so they can never reach the byte compare.
        // Flags are stored extended to i64 because all locals are i64.
        code.i64Const(L.dataStart)
        code.localGet(0)
        code.op(WasmOpcode.i64LeU)
        code.globalGet(ctx.heapGlobal)
        code.localGet(0)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.localSet(aHeap)
        code.i64Const(L.dataStart)
        code.localGet(1)
        code.op(WasmOpcode.i64LeU)
        code.globalGet(ctx.heapGlobal)
        code.localGet(1)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.localSet(bHeap)
        code.localGet(aHeap)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        emitOverrideConsult(
            &code, ctx: ctx, keyLocal: 0, slotOffset: 32,
            callArgs: [0, 1], recL: 11, fnL: 12
        )
        code.end()
        code.end()
        // Both must be heap objects with stringTypeID to compare structurally.
        // strFlag carries the both-strings verdict — bHeap must keep its
        // heap-marker value for the payload compares that follow.
        code.localGet(aHeap)
        code.localGet(bHeap)
        code.op(WasmOpcode.i64And)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(paL)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.localGet(paL)
        code.op(WasmOpcode.i64Eq)
        code.localGet(paL)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.localSet(strFlag)
        code.elseBranch()
        code.i64Const(0)
        code.localSet(strFlag)
        code.end()
        // If both are strings: compare byte length then bytes. Offset +16 is
        // the payload byte count (+8 is the character count — bounding the
        // loop by chars would under-read multi-byte UTF-8).
        code.localGet(strFlag)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(lenL)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.localGet(lenL)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
        code.localSet(iL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(paL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(lenL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(paL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        emitLoadAt(&code, baseLocal: 1, byteOffset: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Load8U()
        code.op(WasmOpcode.i32Eq)
        code.op(WasmOpcode.i32Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        // Boxed floating-point equality matches Kotlin equals: NaNs compare
        // equal and the sign bit distinguishes zero.
        code.localGet(aHeap)
        code.localGet(bHeap)
        code.op(WasmOpcode.i64And)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(paL)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
        code.localSet(pbL)
        code.localGet(pbL)
        code.localGet(paL)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        // Concrete mutable map entries use live value getters, not the
        // cached pair slot. Snapshot lhs then rhs before comparing keys.
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.collections.MutableMap.MutableEntry"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        for (entry, key, value) in [(0, lenL, iL), (1, paL, pbL)] {
            emitLoadAt(&code, baseLocal: entry, byteOffset: L.pairFirstOffset)
            code.localSet(key)
            code.localGet(entry)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localSet(value)
        }
        for (left, right) in [(lenL, paL), (iL, pbL)] {
            code.localGet(left)
            code.localGet(right)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (classID, primitive) in Self.valueClassHashPrimitives(ctx)
        where primitive == .long || primitive == .ulong
        {
            code.localGet(paL)
            code.i64Const(classID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxPayloadOffset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.valueClassBoxPayloadOffset)
            code.op(WasmOpcode.i64Eq)
            code.i64ExtendFromComparison()
            code.op(WasmOpcode.return)
            code.end()
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxPayloadOffset)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.valueClassBoxPayloadOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.op(WasmOpcode.return)
        code.end()
        // Nominal tuple constructors carry distinct tags. Compare their
        // fields in source order through the existing erased ABI.
        for (nominal, offsets) in Self.structuralTupleOffsets {
            code.localGet(paL)
            code.i64Const(Self.stableNominalTypeID(nominal))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            for offset in offsets {
                emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
                emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
                emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
                code.globalGet(ctx.thrownGlobal)
                code.i64Truthy()
                code.openIf()
                code.i64Const(0)
                code.op(WasmOpcode.return)
                code.end()
                code.op(WasmOpcode.i64Eqz)
                code.openIf()
                code.i64Const(0)
                code.op(WasmOpcode.return)
                code.end()
            }
            code.i64Const(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Long"))
        code.op(WasmOpcode.i64Eq)
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.ULong"))
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        // IntRange's nominal gate is already shared by both operands.
        // Empty ranges of this family compare equal despite their bounds.
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.ranges.IntRange"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitIntRangeEmpty(&code, receiver: 0)
        emitIntRangeEmpty(&code, receiver: 1)
        code.op(WasmOpcode.i32And)
        code.openIf()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        for offset in [Int64(16), 24] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64Eq)
        }
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitBoxedFloatingEquality(&code, isFloat: false)
        code.op(WasmOpcode.return)
        code.end()
        // Both heap operands already have the same nominal type. Reuse the
        // Result helper so erased equality compares the active payload only.
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Result"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_runtime_result_equals", 2)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitBoxedFloatingEquality(&code, isFloat: true)
        code.op(WasmOpcode.return)
        code.end()
        // LongRange carriers have step one; compare only matching nominal
        // ranges and keep the existing identity/override routes above.
        code.localGet(paL)
        code.i64Const(Self.stableNominalTypeID("kotlin.ranges.LongRange"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_range_isEmpty", 1)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_range_isEmpty", 1)
        code.elseBranch()
        for offset in [Int64(16), 24] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: offset)
            code.op(WasmOpcode.i64Eq)
        }
        code.op(WasmOpcode.i32And)
        code.i64ExtendFromComparison()
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        code.end()
        // Collection families compare per-operand, not via a shared typeID:
        // `listOf(1,2) == mutableListOf(1,2)` is true on the JVM
        // (AbstractList.equals covers every List), and sibling Set
        // implementations compare order-free under AbstractSet.equals.
        // aHeap/bHeap are repurposed as the two backing arrays here.
        code.localGet(paL)
        code.i64Const(L.listTypeID)
        code.op(WasmOpcode.i64Eq)
        code.localGet(paL)
        code.i64Const(L.arrayListTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(paL)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(pbL)
        code.i64Const(L.listTypeID)
        code.op(WasmOpcode.i64Eq)
        code.localGet(pbL)
        code.i64Const(L.arrayListTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(pbL)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i32And)
        code.openIf()
        emitStructuralListViewCheck(&code, ctx: ctx, typeLocal: paL, receiverLocal: 0)
        emitStructuralListViewCheck(&code, ctx: ctx, typeLocal: pbL, receiverLocal: 1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.listCountOffset)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(aHeap)
        emitLoadAt(&code, baseLocal: 1, byteOffset: L.listArrayOffset)
        code.localSet(bHeap)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(lenL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(lenL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(aHeap)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(bHeap)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        // Set boxes (same layout) compare order-free: equal sizes and every
        // element of A occurs in B — AbstractSet.equals. jL/foundL are the
        // inner scan state. The gate is the Set family on *both* operands so
        // `setOf == linkedSetOf` works across sibling type IDs.
        let jL = 7, foundL = 8
        do {
            for side in [paL, pbL] {
                emitNominalMembership(&code, local: side, names: setNominalNames)
            }
            code.op(WasmOpcode.i32And)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.listCountOffset)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
            code.localSet(aHeap)
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.listArrayOffset)
            code.localSet(bHeap)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.localSet(lenL)
            code.i64Const(0)
            code.localSet(iL)
            code.openBlock()
            code.openLoop()
            code.localGet(iL)
            code.localGet(lenL)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            code.localGet(aHeap)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.localSet(paL)
            code.i64Const(0)
            code.localSet(foundL)
            code.i64Const(0)
            code.localSet(jL)
            code.openBlock()
            code.openLoop()
            code.localGet(jL)
            code.localGet(lenL)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            code.localGet(foundL)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.brIf(1)
            code.localGet(paL)
            code.localGet(bHeap)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(jL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localSet(foundL)
            code.localGet(jL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(jL)
            code.br(0)
            code.end()
            code.end()
            code.localGet(foundL)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(iL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(iL)
            code.br(0)
            code.end()
            code.end()
            code.i64Const(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Map boxes compare order-free over entries: equal sizes and every
        // key of A maps to an equal value in B — AbstractMap.equals. A
        // missing key and a present-null value are distinguished via
        // `__kk_map_contains_key` exactly like the JVM's get+containsKey pair.
        do {
            for side in [paL, pbL] {
                emitNominalMembership(&code, local: side, names: mapNominalNames)
            }
            code.op(WasmOpcode.i32And)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.mapCountOffset)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
            code.localSet(aHeap)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
            code.localSet(bHeap)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
            code.localSet(lenL)
            code.i64Const(0)
            code.localSet(iL)
            code.openBlock()
            code.openLoop()
            code.localGet(iL)
            code.localGet(lenL)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            code.localGet(aHeap)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.localSet(jL)
            code.localGet(bHeap)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.localSet(foundL)
            code.localGet(1)
            code.localGet(jL)
            emitHelperCall(&code, ctx: ctx, "__kk_map_get", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localSet(paL)
            code.localGet(paL)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(foundL)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(1)
            code.localGet(jL)
            emitHelperCall(&code, ctx: ctx, "__kk_map_contains_key", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.elseBranch()
            code.localGet(foundL)
            code.localGet(paL)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.end()
            code.localGet(iL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(iL)
            code.br(0)
            code.end()
            code.end()
            code.i64Const(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.end()
        code.localGet(aHeap)
        code.localGet(bHeap)
        code.op(WasmOpcode.i64Ne)
        code.openIf(result: .i64)
        code.localGet(aHeap)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf(result: .i64)
        code.localGet(1)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitPrimitiveBoxRawEquality(&code, boxLocal: 0, rawLocal: 1)
        code.end()
        code.elseBranch()
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitPrimitiveBoxRawEquality(&code, boxLocal: 1, rawLocal: 0)
        code.end()
        code.end()
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.end()
    }

    // The only IntRange box constructors (rangeTo and rangeUntil)
    // store signed Int endpoints and a step of exactly one.
    private static func emitIntRangeEmpty(_ code: inout WasmCode, receiver: Int) {
        emitLoadAt(&code, baseLocal: receiver, byteOffset: 16)
        emitLoadAt(&code, baseLocal: receiver, byteOffset: 24)
        code.op(WasmOpcode.i64GtS)
    }

    private static func emitBoxedFloatingEquality(
        _ code: inout WasmCode,
        isFloat: Bool
    ) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        if isFloat { code.op(WasmOpcode.i32WrapI64) }
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        if isFloat { code.op(WasmOpcode.i32WrapI64) }
        code.op(isFloat ? WasmOpcode.i32Eq : WasmOpcode.i64Eq)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.bitsToFloatingPoint(isFloat: isFloat)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.bitsToFloatingPoint(isFloat: isFloat)
        code.op(isFloat ? WasmOpcode.f32Ne : WasmOpcode.f64Ne)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.bitsToFloatingPoint(isFloat: isFloat)
        emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
        code.bitsToFloatingPoint(isFloat: isFloat)
        code.op(isFloat ? WasmOpcode.f32Ne : WasmOpcode.f64Ne)
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32Or)
        code.i64ExtendFromComparison()
    }

    private static func emitPrimitiveBoxRawEquality(
        _ code: inout WasmCode,
        boxLocal: Int,
        rawLocal: Int
    ) {
        // Keep the Long-first header check: the ULong check is only reached
        // after a miss. Both accepted nominal kinds compare the same payload.
        emitLoadAt(&code, baseLocal: boxLocal, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.Long"))
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i32)
        code.i32Const(1)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: boxLocal, byteOffset: L.typeIDOffset)
        code.i64Const(Self.stableNominalTypeID("kotlin.ULong"))
        code.op(WasmOpcode.i64Eq)
        code.end()
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: boxLocal, byteOffset: 16)
        code.localGet(rawLocal)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        code.elseBranch()
        code.i64Const(0)
        code.end()
    }

    static func emitIdentityEqBody(_ code: inout WasmCode) {
        code.localGet(0)
        code.localGet(1)
        code.op(WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
    }

    static func emitIdentityHashBody(_ code: inout WasmCode) {
        code.localGet(0)
    }

    /// Wasm's stable identity is its existing raw identity word. The public
    /// native identityHashCode ABI additionally maps both null representations
    /// to zero. No heap-address guessing or structural hashing is needed.
    static func emitNativeIdentityHashBody(_ code: inout WasmCode) {
        emitIsNullish(&code, local: 0)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitIdentityHashBody(&code)
        code.end()
    }

    static func emitObjToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(0)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
    }

    static func emitElemHashBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let tidL = argumentCount, hL = argumentCount + 1, iL = argumentCount + 2
        let dL = argumentCount + 3, lenL = argumentCount + 4
        code.localGet(0)
        code.i64Const(0)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(L.dataStart)
        code.localGet(0)
        code.op(WasmOpcode.i64LeU)
        code.globalGet(ctx.heapGlobal)
        code.localGet(0)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(tidL)
        code.localGet(tidL)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        emitOverrideConsult(
            &code, ctx: ctx, keyLocal: 0, slotOffset: 40,
            callArgs: [0], recL: argumentCount + 5, fnL: argumentCount + 6
        )
        code.end()
        // Hash the same live entry snapshot with Kotlin's key/value XOR.
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.collections.MutableMap.MutableEntry"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairFirstOffset)
        code.localSet(hL)
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
        code.globalGet(ctx.thrownGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localSet(iL)
        for field in [hL, iL] {
            code.localGet(field)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.op(WasmOpcode.i64Xor)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(tidL)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxMarkerOffset)
        code.i64Const(L.valueClassBoxMarker)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (classID, primitive) in Self.valueClassHashPrimitives(ctx) {
            code.localGet(tidL)
            code.i64Const(classID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            Self.emitValueClassPayloadHash(
                &code,
                ctx: ctx,
                primitive: primitive,
                boxLocal: 0,
                pointerLocal: iL,
                valueLocal: hL
            )
            code.op(WasmOpcode.return)
            code.end()
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.valueClassBoxPayloadOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
        code.op(WasmOpcode.return)
        code.end()
        // Nominal tuple hashes fold fields with Kotlin's wrapping Int formula.
        for (nominal, offsets) in Self.structuralTupleOffsets {
            code.localGet(tidL)
            code.i64Const(Self.stableNominalTypeID(nominal))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            for (index, offset) in offsets.enumerated() {
                emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
                emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
                code.globalGet(ctx.thrownGlobal)
                code.i64Truthy()
                code.openIf()
                code.i64Const(0)
                code.op(WasmOpcode.return)
                code.end()
                if index > 0 {
                    code.op(WasmOpcode.i64Add)
                }
                if index + 1 < offsets.count {
                    code.i64Const(31)
                    code.op(WasmOpcode.i64Mul)
                }
            }
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Match the Kotlin String hash by folding UTF-16 code units and
        // narrowing the result to the signed Int ABI.
        code.localGet(tidL)
        code.i64Const(L.stringTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        let record = argumentCount + 5
        func beginHashStep(_ code: inout WasmCode) {
            code.localGet(hL)
            code.i64Const(31)
            code.op(WasmOpcode.i64Mul)
        }
        func endHashStep(_ code: inout WasmCode) {
            code.op(WasmOpcode.i64Add)
            code.localSet(hL)
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        code.localSet(dL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(lenL)
        code.i64Const(0)
        code.localSet(hL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(lenL)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        code.localGet(dL)
        code.localGet(lenL)
        code.localGet(iL)
        emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_read_wtf8_scalar", 3)
        code.localTee(record)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // Malformed legacy bytes have no valid UTF-16 code unit. Continue
        // deterministically one byte at a time without reading beyond them.
        code.i64Const((1 << 32) | 0xFFFD)
        code.localSet(record)
        code.end()
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(4)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        beginHashStep(&code)
        emitUTF16Surrogate(&code, record: record, low: false)
        endHashStep(&code)
        beginHashStep(&code)
        emitUTF16Surrogate(&code, record: record, low: true)
        endHashStep(&code)
        code.elseBranch()
        beginHashStep(&code)
        code.localGet(record)
        code.i64Const(0xFFFF_FFFF)
        code.op(WasmOpcode.i64And)
        endHashStep(&code)
        code.end()
        code.localGet(iL)
        code.localGet(record)
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(hL)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.ranges.IntRange"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitIntRangeEmpty(&code, receiver: 0)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.i64Const(31)
        code.op(WasmOpcode.i64Mul)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Double"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.f64ReinterpretI64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Ne)
        code.openIf(result: .i64)
        code.i64Const(0x7FF8_0000)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localTee(hL)
        code.localGet(hL)
        emitFoldedI64Hash(&code)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        // A nominal Result hashes the active success value or failure
        // exception, just like the underlying Kotlin value class.
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Result"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.end()
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
        code.op(WasmOpcode.return)
        code.end()
        for fqName in ["kotlin.Long", "kotlin.ULong"] {
            code.localGet(tidL)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            emitFoldedI64Hash(&code)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.ranges.LongRange"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_range_isEmpty", 1)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitPrimitiveHashFromRawValue(&code, primitive: .long, valueLocal: hL)
        code.i64Const(31)
        code.op(WasmOpcode.i64Mul)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        emitPrimitiveHashFromRawValue(&code, primitive: .long, valueLocal: hL)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.end()
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(tidL)
        code.i64Const(Self.stableNominalTypeID("kotlin.Float"))
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        emitPrimitiveHashFromRawValue(&code, primitive: .float, valueLocal: hL)
        code.op(WasmOpcode.return)
        code.end()
        emitNominalMembership(
            &code, local: tidL, names: ["kotlin.collections.List"] + setNominalNames + mapNominalNames
        )
        code.localGet(tidL)
        code.i64Const(L.listTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(tidL)
        code.i64Const(L.arrayListTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(tidL)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_collection_hash", 1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.elseBranch()
        code.localGet(0)
        code.end()
    }

    // Reuse the ordinary view read check before a structural operation
    // touches a concrete ListView's stored count or array window.
    private static func emitStructuralListViewCheck(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeLocal: Int,
        receiverLocal: Int
    ) {
        code.localGet(typeLocal)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        code.localGet(receiverLocal)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_view_check", 1)
        code.op(WasmOpcode.i32WrapI64)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.end()
    }

    private static func valueClassHashPrimitives(
        _ ctx: WasmModuleContext
    ) -> [(classID: Int64, primitive: PrimitiveType)] {
        guard let symbols = ctx.symbols, let types = ctx.types else { return [] }
        var seenSymbols = Set<SymbolID>()
        var seenClassIDs = Set<Int64>()
        var result: [(classID: Int64, primitive: PrimitiveType)] = []
        for declaration in ctx.kir.arena.declarations {
            guard case let .nominalType(nominal) = declaration,
                  seenSymbols.insert(nominal.symbol).inserted,
                  let symbol = symbols.symbol(nominal.symbol),
                  symbol.flags.contains(.valueType),
                  let underlying = symbols.effectiveValueClassUnderlyingType(for: nominal.symbol)
            else { continue }
            var visited: Set<SymbolID> = [nominal.symbol]
            guard let primitive = Self.valueClassHashPrimitive(
                underlying, symbols: symbols, types: types, visited: &visited
            ) else { continue }
            let fqName = symbol.fqName.map { ctx.interner.resolve($0) }.joined(separator: ".")
            guard !fqName.isEmpty else { continue }
            let classID = Self.stableNominalTypeID(fqName)
            guard seenClassIDs.insert(classID).inserted else { continue }
            result.append((classID, primitive))
        }
        return result
    }

    private static func valueClassHashPrimitive(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        visited: inout Set<SymbolID>
    ) -> PrimitiveType? {
        switch types.kind(of: type) {
        case let .primitive(primitive, .nonNull):
            return primitive
        case let .classType(classType) where classType.nullability == .nonNull:
            guard let symbol = symbols.symbol(classType.classSymbol),
                  symbol.flags.contains(.valueType),
                  visited.insert(classType.classSymbol).inserted,
                  let underlying = symbols.effectiveValueClassUnderlyingType(for: classType.classSymbol)
            else { return nil }
            return Self.valueClassHashPrimitive(
                underlying, symbols: symbols, types: types, visited: &visited
            )
        default:
            return nil
        }
    }

    private static func emitValueClassPayloadHash(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        primitive: PrimitiveType,
        boxLocal: Int,
        pointerLocal: Int,
        valueLocal: Int
    ) {
        let boxedTypeID: Int64? = switch primitive {
        case .float: Self.stableNominalTypeID("kotlin.Float")
        case .double: Self.stableNominalTypeID("kotlin.Double")
        default: nil
        }
        emitLoadAt(&code, baseLocal: boxLocal, byteOffset: L.valueClassBoxPayloadOffset)
        code.localSet(pointerLocal)
        func emitRawPointerHash() {
            code.localGet(pointerLocal)
            Self.emitPrimitiveHashFromRawValue(
                &code, primitive: primitive, valueLocal: valueLocal
            )
        }
        if let boxedTypeID {
            emitIsHeapObject(&code, ctx: ctx, valueLocal: pointerLocal)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: pointerLocal, byteOffset: L.typeIDOffset)
            code.i64Const(boxedTypeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.localGet(pointerLocal)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
            code.elseBranch()
            emitRawPointerHash()
            code.end()
            code.elseBranch()
            emitRawPointerHash()
            code.end()
        } else {
            emitRawPointerHash()
        }
    }

    // Two copies of the payload are already on the Wasm stack.
    private static func emitFoldedI64Hash(_ code: inout WasmCode) {
        code.i64Const(32)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Xor)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
    }

    private static func emitPrimitiveHashFromRawValue(
        _ code: inout WasmCode,
        primitive: PrimitiveType,
        valueLocal: Int
    ) {
        code.localSet(valueLocal)
        switch primitive {
        case .long, .ulong:
            code.localGet(valueLocal)
            code.localGet(valueLocal)
            emitFoldedI64Hash(&code)
        case .double:
            code.localGet(valueLocal)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.localGet(valueLocal)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f64Ne)
            code.openIf(result: .i64)
            code.i64Const(0x7FF8_0000)
            code.elseBranch()
            code.localGet(valueLocal)
            code.localGet(valueLocal)
            emitFoldedI64Hash(&code)
            code.end()
        case .float:
            code.localGet(valueLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.localGet(valueLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f32Ne)
            code.openIf(result: .i64)
            code.i64Const(0x7FC0_0000)
            code.elseBranch()
            code.localGet(valueLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
            code.end()
        case .int, .byte, .short, .uint:
            code.localGet(valueLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        case .boolean, .char, .ubyte, .ushort:
            code.localGet(valueLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32U)
        }
    }

    static func emitCollectionHashBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let tidL = argumentCount, hL = argumentCount + 1, iL = argumentCount + 2
        let arrL = argumentCount + 3, valsL = argumentCount + 4, cntL = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(tidL)
        let listTypeIDs = ["kotlin.collections.List"]
        let setTypeIDs = setNominalNames
        let mapTypeIDs = mapNominalNames
        func pushElemLoad(_ fromVals: Bool) {
            code.localGet(fromVals ? valsL : arrL)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
        }
        func pushElemHash(_ fromVals: Bool) {
            pushElemLoad(fromVals)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
            // A user hashCode override may throw. Return before any later
            // element (including a map value) can replace that exception.
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        enum CollectionKind: Equatable {
            case list, set, map
        }
        func emitHashLoop(_ kind: CollectionKind) {
            code.openIf()
            if kind == .list {
                emitStructuralListViewCheck(&code, ctx: ctx, typeLocal: tidL, receiverLocal: 0)
            }
            switch kind {
            case .list, .set:
                emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
                code.localSet(arrL)
                emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            case .map:
                emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
                code.localSet(arrL)
                emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
                code.localSet(valsL)
                emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
            }
            code.localSet(cntL)
            code.i64Const(kind == .list ? 1 : 0)
            code.localSet(hL)
            code.i64Const(0)
            code.localSet(iL)
            code.openBlock()
            code.openLoop()
            code.localGet(iL)
            code.localGet(cntL)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            code.localGet(hL)
            if kind == .list {
                code.i64Const(31)
                code.op(WasmOpcode.i64Mul)
            }
            pushElemHash(false)
            if kind == .map {
                pushElemHash(true)
                code.op(WasmOpcode.i64Xor)
            }
            code.op(WasmOpcode.i64Add)
            code.localSet(hL)
            code.localGet(iL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(iL)
            code.br(0)
            code.end()
            code.end()
            code.localGet(hL)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(tidL)
        code.i64Const(L.listTypeID)
        code.op(WasmOpcode.i64Eq)
        code.localGet(tidL)
        code.i64Const(L.arrayListTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.localGet(tidL)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        for fqName in listTypeIDs {
            code.localGet(tidL)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32Or)
        }
        emitHashLoop(.list)
        for (i, fqName) in setTypeIDs.enumerated() {
            code.localGet(tidL)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            if i > 0 { code.op(WasmOpcode.i32Or) }
        }
        emitHashLoop(.set)
        for (i, fqName) in mapTypeIDs.enumerated() {
            code.localGet(tidL)
            code.i64Const(Self.stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            if i > 0 { code.op(WasmOpcode.i32Or) }
        }
        emitHashLoop(.map)
        code.localGet(0)
    }
}
