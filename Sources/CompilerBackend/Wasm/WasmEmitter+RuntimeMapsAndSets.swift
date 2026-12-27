import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitContainsAllBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let itL = argumentCount, eL = argumentCount + 1
        func returnIfThrew() {
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        returnIfThrew()
        code.localSet(itL)
        code.openBlock()
        code.openLoop()
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        returnIfThrew()
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(itL)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        returnIfThrew()
        code.localSet(eL)
        code.localGet(0)
        code.localGet(eL)
        emitHelperCall(&code, ctx: ctx, "__kk_set_contains", 2)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.br(0)
        code.end()
        code.end()
        code.i64Const(1)
    }

    /// `(first, second) -> Pair box` (slot2=first, slot3=second, mapRef=0).
    /// Locals: argumentCount = pair object.
    static func emitPairNewBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        code.i64Const(6)
        code.i64Const(stableNominalTypeID("kotlin.Pair"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(argumentCount)
        emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.pairFirstOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.pairSecondOffset, valueLocal: 1)
        emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: L.pairMapRefOffset, value: 0)
        emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: L.pairMapKeyOffset, value: 0)
        code.localGet(argumentCount)
    }

    private static func setTypeID(for name: String) -> Int64 {
        switch name {
        case "__kk_hash_set_of", "__kk_hash_set_new_checked":
            return stableNominalTypeID("kotlin.collections.HashSet")
        case "__kk_linked_hash_set_of":
            return stableNominalTypeID("kotlin.collections.LinkedHashSet")
        default:
            return stableNominalTypeID("kotlin.collections.Set")
        }
    }

    private static func mapTypeID(for name: String) -> Int64 {
        switch name {
        case "__kk_hash_map_of", "__kk_hash_map_of_pairs":
            return stableNominalTypeID("kotlin.collections.HashMap")
        case "__kk_linked_hash_map_of", "__kk_linked_hash_map_of_pairs":
            return stableNominalTypeID("kotlin.collections.LinkedHashMap")
        default:
            return stableNominalTypeID("kotlin.collections.Map")
        }
    }

    static func emitCollectionItableRegistrations(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        objectLocal: Int,
        set: Bool,
        entry: Bool
    ) {
        let regIface = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_iface", argumentCount: 3
        )
        let regMethod = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_method", argumentCount: 4
        )
        func reg(_ fqName: String, slot: Int64) {
            code.localGet(objectLocal)
            code.i64Const(stableNominalTypeID(fqName))
            code.i64Const(slot)
            code.call(regIface)
            code.op(WasmOpcode.drop)
        }
        func method(_ slot: Int64, _ methodSlot: Int64, _ helper: String, arity: Int) {
            code.localGet(objectLocal)
            code.i64Const(slot)
            code.i64Const(methodSlot)
            code.i64Const(Int64(ctx.module.tableSlot(
                forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: arity)
            )))
            code.call(regMethod)
            code.op(WasmOpcode.drop)
        }
        if set {
            // Iterable(0)/Sequence(1)/MutableIterable(2) come from
            // `emitListBoxBody` — set boxes share that allocation path.
            // Collection.ifaceSlot=3, m4=size; Set.ifaceSlot=4, m1=contains,
            // m3=size (slot numbering per the native registration table).
            reg("kotlin.collections.Collection", slot: 3)
            method(3, 4, "__kk_set_size", arity: 1)
            reg("kotlin.collections.Set", slot: 4)
            method(4, 1, "__kk_set_contains", arity: 2)
            method(4, 3, "__kk_set_size", arity: 1)
        }
        if entry {
            // Map.Entry.ifaceSlot=0, m0=key, m1=value — the pair getters serve
            // as the accessors (mapRef/mapKey make `second` a live map view).
            reg("kotlin.collections.Map.Entry", slot: 0)
            method(0, 0, "__kk_pair_first", arity: 1)
            method(0, 1, "__kk_pair_second", arity: 1)
            // MutableMap.MutableEntry.ifaceSlot=1, m0=setValue.
            reg("kotlin.collections.MutableMap.MutableEntry", slot: 1)
            method(1, 0, "__kk_mutable_map_entry_setValue", arity: 2)
        }
    }

    static func emitIterableIteratorBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        code.localGet(0)
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.collections.Iterable"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
    }

    /// A collection receiver is an allocated Kotlin object. Unlike the
    /// general itable helper, this path need not admit static String boxes.
    static func emitCollectionHeapReceiverGuard(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        missingResult: Int64,
        missingThrowable: String? = nil
    ) {
        // Like the runtime nominal type check, reject non-heap carriers before
        // reading headers. Also require both object slots used by itable lookup.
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
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        if let missingThrowable {
            emitHelperCall(&code, ctx: ctx, missingThrowable, 0)
            code.globalSet(ctx.thrownGlobal)
        }
        code.i64Const(missingResult)
        code.op(WasmOpcode.return)
        code.end()
    }

    /// Dynamic source objects and boxed collections both enter here. Box
    /// itables point at the separate storage helper, never at this wrapper.
    static func emitMutableContainerDispatch(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        interface: String,
        methodSlot: Int64,
        storageHelper: String,
        missingResult: Int64,
        unregisteredStorageTypes: [Int64],
        missingThrowable: String? = nil
    ) {
        func emitMissingReceiver(_ code: inout WasmCode) {
            if let missingThrowable {
                emitHelperCall(&code, ctx: ctx, missingThrowable, 0)
                code.globalSet(ctx.thrownGlobal)
            }
            code.i64Const(missingResult)
            code.op(WasmOpcode.return)
        }

        let methodLocal = argumentCount
        emitCollectionHeapReceiverGuard(&code, ctx: ctx, missingResult: missingResult, missingThrowable: missingThrowable)
        code.localGet(0)
        code.i64Const(stableNominalTypeID(interface))
        code.i64Const(methodSlot)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(methodLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // A legacy raw view can lack itable registration. Only exact known
        // storage types may call a helper that reads the boxed layout.
        for typeID in unregisteredStorageTypes {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(typeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            for arg in 0..<argumentCount { code.localGet(arg) }
            emitHelperCall(&code, ctx: ctx, storageHelper, argumentCount)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitMissingReceiver(&code)
        code.end()
        for arg in 0..<argumentCount { code.localGet(arg) }
        code.localGet(methodLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(argumentCount)))
    }

    /// Resolve the ordinary Iterable iterator method when a Set is source-defined.
    /// Native-layout sets retain their existing iteration implementation.
    static func emitCheckedSetIteratorBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let methodLocal = argumentCount
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.collections.Iterable"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(methodLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        for fqName in [
            "kotlin.collections.Set", "kotlin.collections.MutableSet",
            "kotlin.collections.HashSet", "kotlin.collections.LinkedHashSet",
        ] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_list_iterator", 1)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitLiteralString(&code, ctx: ctx, "Set.iterator is unavailable")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(methodLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
    }

    /// list/set boxes carry `count@24`, map boxes `count@32`; anything else
    /// falls back to the `Collection` itable getter (method slot 4).
    static func emitCollectionSizeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        let typeLocal = 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(typeLocal)
        for fqName in [
            "kotlin.collections.Map", "kotlin.collections.MutableMap",
            "kotlin.collections.HashMap", "kotlin.collections.LinkedHashMap",
        ] {
            code.localGet(typeLocal)
            code.i64Const(stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Everything else with a registered Collection itable answers through
        // the size getter (list/set boxes share count@24 either way, so the
        // itable path covers them too — but only if Collection is registered;
        // list boxes aren't, so read the shared layout directly for them).
        for typeID in [L.listTypeID, L.arrayListTypeID] {
            code.localGet(typeLocal)
            code.i64Const(typeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.op(WasmOpcode.return)
            code.end()
        }
        for fqName in [
            "kotlin.collections.Set", "kotlin.collections.MutableSet",
            "kotlin.collections.HashSet", "kotlin.collections.LinkedHashSet",
        ] {
            code.localGet(typeLocal)
            code.i64Const(stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Generic Collection-typed receivers (Kotlin-defined collections):
        // Collection.size getter lives at method slot 4.
        code.localGet(0)
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.collections.Collection"))
        code.i64Const(4)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(typeLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(typeLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
    }

    /// Checked Map properties follow the registered getter, not an assumed
    /// map-box layout. Wasm's ordinary exception channel travels through the
    /// normal single-receiver indirect call.
    static func emitCheckedMapPropertyBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        methodSlot: Int64,
        propertyName: String,
        fallbackHelper: String
    ) {
        let methodLocal = argumentCount
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.collections.Map"))
        code.i64Const(methodSlot)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(methodLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // Only recognized built-in map layouts may use their direct
        // nonthrowing helper when no source getter is registered.
        for fqName in [
            "kotlin.collections.Map", "kotlin.collections.MutableMap",
            "kotlin.collections.HashMap", "kotlin.collections.LinkedHashMap",
        ] {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID(fqName))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, fallbackHelper, 1)
            code.op(WasmOpcode.return)
            code.end()
        }
        emitLiteralString(&code, ctx: ctx, "Map.\(propertyName) getter is unavailable")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_state_exception_new_message")
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(methodLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
    }

    private static func emitCollectionTypeEdges(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        edges: [(String, String)]
    ) {
        let edgeHelper = ctx.emittedHelperIndex(
            for: "kk_type_register_super", argumentCount: 2
        )
        for (child, parent) in edges {
            code.i64Const(stableNominalTypeID(child))
            code.i64Const(stableNominalTypeID(parent))
            code.call(edgeHelper)
            code.op(WasmOpcode.drop)
        }
    }

    static func emitSetOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let uniqArr = argumentCount, uniqCount = argumentCount + 1
        let iL = argumentCount + 2, elemL = argumentCount + 3
        let jL = argumentCount + 4, foundL = argumentCount + 5, boxL = argumentCount + 6
        let tagL = argumentCount + 7, flagsL = argumentCount + 8
        emitCollectionTypeEdges(&code, ctx: ctx, edges: [
            ("kotlin.collections.MutableCollection", "kotlin.collections.Collection"),
            ("kotlin.collections.Collection", "kotlin.collections.Iterable"),
            ("kotlin.collections.MutableSet", "kotlin.collections.MutableCollection"),
            ("kotlin.collections.MutableSet", "kotlin.collections.Set"),
            ("kotlin.collections.Set", "kotlin.collections.Collection"),
            ("kotlin.collections.AbstractMutableSet", "kotlin.collections.MutableSet"),
            ("kotlin.collections.HashSet", "kotlin.collections.AbstractMutableSet"),
            ("kotlin.collections.HashSet", "kotlin.collections.MutableSet"),
            ("kotlin.collections.HashSet", "kotlin.collections.Set"),
            ("kotlin.collections.LinkedHashSet", "kotlin.collections.HashSet"),
            ("kotlin.collections.LinkedHashSet", "kotlin.collections.MutableSet"),
            ("kotlin.collections.LinkedHashSet", "kotlin.collections.Set"),
        ])
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(uniqArr)
        code.i64Const(0)
        code.localSet(uniqCount)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(1)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(elemL)
        code.i64Const(0)
        code.localSet(jL)
        code.i64Const(0)
        code.localSet(foundL)
        code.openBlock()
        code.openLoop()
        code.localGet(jL)
        code.localGet(uniqCount)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(uniqArr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(jL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(elemL)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.localSet(foundL)
        code.br(2)
        code.end()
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
        code.localGet(uniqArr)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(uniqCount)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(elemL)
        code.i64Store(offset: 0)
        code.localGet(uniqCount)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(uniqCount)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        // KUU-4144: mirror the native tag split — `setOf`/`emptySet` results
        // of 0 or 1 elements keep the read-only `Set` tag + freeze (shared
        // `EmptySet`/`Collections$SingletonSet` on the JVM), while 2+
        // elements and the `setOfNotNull(vararg)` overload produce mutable
        // `LinkedHashSet` impls. The single-element `setOfNotNull` overload
        // always freezes, matching its native callee.
        let setNominalID = stableNominalTypeID("kotlin.collections.Set")
        let linkedHashSetNominalID = stableNominalTypeID("kotlin.collections.LinkedHashSet")
        switch name {
        case "__kk_set_of_not_null":
            code.i64Const(linkedHashSetNominalID)
            code.localSet(tagL)
            code.i64Const(0)
            code.localSet(flagsL)
        case "__kk_set_of_not_null_single":
            code.i64Const(setNominalID)
            code.localSet(tagL)
            code.i64Const(1)
            code.localSet(flagsL)
        case "__kk_set_of":
            // `__kk_emptySet` delegates here with count 0. The tag decision
            // follows the supplied element count (param 1), not the deduped
            // uniqCount — `setOf(1, 1)` is a `LinkedHashSet` on the JVM.
            code.localGet(1)
            code.i64Const(2)
            code.op(WasmOpcode.i64LtS)
            code.openIf(result: .i64)
            code.i64Const(setNominalID)
            code.elseBranch()
            code.i64Const(linkedHashSetNominalID)
            code.end()
            code.localSet(tagL)
            code.localGet(1)
            code.i64Const(2)
            code.op(WasmOpcode.i64LtS)
            code.i64ExtendFromComparison()
            code.localSet(flagsL)
        default:
            code.i64Const(setTypeID(for: name))
            code.localSet(tagL)
            code.i64Const(0)
            code.localSet(flagsL)
        }
        emitListBoxBody(
            &code, ctx: ctx,
            typeID: setTypeID(for: name), readOnly: false,
            arrayLocal: uniqArr, countLocal: uniqCount, objectLocal: boxL,
            listItables: false,
            typeIDLocal: tagL, readOnlyLocal: flagsL
        )
        emitCollectionItableRegistrations(&code, ctx: ctx, objectLocal: boxL, set: true, entry: false)
        code.localGet(boxL)
    }

    static func emitSetContainsBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let iL = argumentCount
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(iL + 1)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(iL + 1)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    static func emitMutableSetAddBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let countL = argumentCount, arrL = argumentCount + 1, capL = argumentCount + 2
        let iL = argumentCount + 3, dupL = argumentCount + 4, newArrL = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(countL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(arrL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.localSet(dupL)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(dupL)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: arrL, byteOffset: L.metaOffset)
        code.localSet(capL)
        code.localGet(countL)
        code.localGet(capL)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(capL)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localGet(capL)
        code.op(WasmOpcode.i64Eqz)
        code.i64ExtendFromComparison()
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(newArrL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(newArrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(newArrL)
        code.localSet(arrL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset, valueLocal: newArrL)
        code.end()
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(countL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(1)
        code.i64Store(offset: 0)
        code.localGet(countL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(countL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listCountOffset, valueLocal: countL)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(1)
    }

    static func emitMutableSetRemoveBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let countL = argumentCount, arrL = argumentCount + 1
        let iL = argumentCount + 2, jL = argumentCount + 3, hitL = argumentCount + 4
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(countL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(arrL)
        code.i64Const(0)
        code.localSet(iL)
        code.i64Const(0)
        code.localSet(hitL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.localSet(hitL)
        code.localGet(iL)
        code.localSet(jL)
        code.openBlock()
        code.openLoop()
        code.localGet(jL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(jL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(arrL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(jL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(jL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(jL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(countL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(countL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listCountOffset, valueLocal: countL)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.br(2)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(hitL)
    }

    /// Emits the map-box slot stores `{keys, values, count, flags}` into the
    /// object in `objectLocal`. `keys`/`values` are adopted directly.
    private static func emitMapBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        readOnly: Bool,
        keysLocal: Int,
        valuesLocal: Int,
        countLocal: Int?,
        objectLocal: Int,
        typeIDLocal: Int? = nil,
        readOnlyLocal: Int? = nil
    ) {
        code.i64Const(6)
        if let typeIDLocal {
            code.localGet(typeIDLocal)
        } else {
            code.i64Const(typeID)
        }
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objectLocal)
        emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.mapKeysOffset, valueLocal: keysLocal)
        emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.mapValuesOffset, valueLocal: valuesLocal)
        if let countLocal {
            emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.mapCountOffset, valueLocal: countLocal)
        } else {
            emitStoreAtConst(&code, baseLocal: objectLocal, byteOffset: L.mapCountOffset, value: 0)
        }
        if let readOnlyLocal {
            emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.mapFlagsOffset, valueLocal: readOnlyLocal)
        } else {
            emitStoreAtConst(
                &code, baseLocal: objectLocal, byteOffset: L.mapFlagsOffset,
                value: readOnly ? 1 : 0
            )
        }
        emitMapItableRegistrations(&code, ctx: ctx, objectLocal: objectLocal)
        emitConcreteMapAccessSlots(
            &code, ctx: ctx, objectLocal: objectLocal,
            typeID: typeID, typeIDLocal: typeIDLocal
        )
    }

    /// Raw map boxes have no Kotlin constructor to install a class vtable.
    /// Recover concrete access slots from the same nominal layout and member
    /// thunk metadata used for ordinary calls, rather than using slot
    /// constants or redirecting calls on arbitrary source instances.
    private static func emitConcreteMapAccessSlots(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        objectLocal: Int,
        typeID: Int64,
        typeIDLocal: Int?
    ) {
        guard let symbols = ctx.symbols else { return }
        for name in ["HashMap", "LinkedHashMap"] {
            let components = ["kotlin", "collections", name]
            let concreteTypeID = stableNominalTypeID(components.joined(separator: "."))
            guard typeIDLocal != nil || typeID == concreteTypeID else { continue }
            let path = components.map(ctx.interner.intern)
            guard let nominal = symbols.lookupAll(fqName: path).first(where: { candidate in
                guard let owner = symbols.symbol(candidate), owner.kind == .class,
                      symbols.isSourceBackedSymbol(candidate)
                else { return false }
                return symbols.nominalLayout(for: candidate) != nil
            }), let layout = symbols.nominalLayout(for: nominal) else { continue }

            let choices = layout.vtableSlots.compactMap { member, slot -> (slot: Int, helper: String, arity: Int)? in
                guard (0..<L.vtableSlots).contains(slot),
                      let thunk = ctx.memberThunkInfo(for: member),
                      (thunk.helper == "__kk_map_get" && thunk.arity == 2)
                          || (thunk.helper == "__kk_mutable_map_put" && thunk.arity == 3)
                else { return nil }
                return (slot, thunk.helper, thunk.arity)
            }
            let bySlot = Dictionary(grouping: choices, by: { $0.slot })
            guard !bySlot.isEmpty else { continue }
            let register = ctx.emittedHelperIndex(for: "kk_object_register_vtable_method", argumentCount: 3)
            if let typeIDLocal {
                code.localGet(typeIDLocal)
                code.i64Const(concreteTypeID)
                code.op(WasmOpcode.i64Eq)
                code.openIf()
            }
            for slot in bySlot.keys.sorted() {
                guard let entries = bySlot[slot], let entry = entries.first,
                      entries.allSatisfy({ $0.helper == entry.helper && $0.arity == entry.arity })
                else { continue }
                let helper = ctx.emittedHelperIndex(for: entry.helper, argumentCount: entry.arity)
                code.localGet(objectLocal)
                code.i64Const(Int64(slot))
                code.i64Const(Int64(ctx.module.tableSlot(forFunction: helper)))
                code.call(register)
                code.op(WasmOpcode.drop)
            }
            if typeIDLocal != nil { code.end() }
        }
    }

    /// interface-typed receivers (`m.entries` on a `MutableMap<K,V>`-typed
    /// value dispatches `itableDynamic[MutableMap:getterSlot]`) resolve to
    /// the runtime helpers instead of missing the table and calling an
    /// arbitrary funcref. Method slots follow the bundled declaration order
    /// (functions in declaration order, then property getters sorted by
    /// name starting at vtableSize) — the same numbering the frontend's
    /// `itableDynamic` emission computes.
    ///   Map:          isEmpty=0 get=1 containsKey=2 containsValue=3,
    ///                 getters entries=4 keys=5 size=6 values=7
    ///   MutableMap:   put=0 putAll=1 remove=2 clear=3 asJsMapView=4(no impl),
    ///                 getters entries=5 keys=6 values=7
    private static func emitMapItableRegistrations(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        objectLocal: Int
    ) {
        let regIface = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_iface", argumentCount: 3
        )
        let regMethod = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_method", argumentCount: 4
        )
        func reg(_ fqName: String, slot: Int64) {
            code.localGet(objectLocal)
            code.i64Const(stableNominalTypeID(fqName))
            code.i64Const(slot)
            code.call(regIface)
            code.op(WasmOpcode.drop)
        }
        func method(_ slot: Int64, _ methodSlot: Int64, _ helper: String, arity: Int) {
            code.localGet(objectLocal)
            code.i64Const(slot)
            code.i64Const(methodSlot)
            code.i64Const(Int64(ctx.module.tableSlot(
                forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: arity)
            )))
            code.call(regMethod)
            code.op(WasmOpcode.drop)
        }
        reg("kotlin.collections.Map", slot: 0)
        method(0, 0, "__kk_map_is_empty", arity: 1)
        method(0, 1, "__kk_map_get", arity: 2)
        method(0, 2, "__kk_map_contains_key", arity: 2)
        method(0, 3, "__kk_map_contains_value", arity: 2)
        method(0, 4, "__kk_map_entries", arity: 1)
        method(0, 5, "__kk_map_keys", arity: 1)
        method(0, 6, "__kk_map_size", arity: 1)
        method(0, 7, "__kk_map_values", arity: 1)
        reg("kotlin.collections.MutableMap", slot: 1)
        method(1, 0, "__kk_wasm_mutable_map_put_storage", arity: 3)
        method(1, 1, "__kk_mutable_map_putAll", arity: 2)
        method(1, 2, "__kk_mutable_map_remove", arity: 2)
        method(1, 3, "__kk_mutable_map_clear", arity: 1)
        // slot 4 (asJsMapView) is JS-only — left unregistered; the null
        // funcref guard at the call site traps instead of misdispatching.
        method(1, 5, "__kk_map_entries", arity: 1)
        method(1, 6, "__kk_map_keys", arity: 1)
        method(1, 7, "__kk_map_values", arity: 1)
    }

    static func emitMapOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let keysL = argumentCount, valuesL = argumentCount + 1, boxL = argumentCount + 2
        emitCollectionTypeEdges(&code, ctx: ctx, edges: [
            ("kotlin.collections.MutableMap", "kotlin.collections.Map"),
            ("kotlin.collections.AbstractMutableMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.HashMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.HashMap", "kotlin.collections.AbstractMutableMap"),
            ("kotlin.collections.LinkedHashMap", "kotlin.collections.HashMap"),
            ("kotlin.collections.LinkedHashMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.MutableMap.MutableEntry", "kotlin.collections.Map.Entry"),
        ])
        // KUU-4144: `mapOf` mirrors the native split — the 0/1-pair results
        // keep the read-only `Map` tag + freeze (EmptyMap/SingletonMap on the
        // JVM) while 2+ is a mutable `LinkedHashMap`. `__kk_emptyMap` has no
        // count parameter and stays const read-only.
        let readOnly = name == "__kk_map_of" || name == "__kk_emptyMap"
        let tagL = argumentCount + 3, flagsL = argumentCount + 4
        let readOnlyMapOf = name == "__kk_map_of" && argumentCount >= 3
        if readOnlyMapOf {
            code.localGet(2)
            code.i64Const(2)
            code.op(WasmOpcode.i64LtS)
            code.openIf(result: .i64)
            code.i64Const(stableNominalTypeID("kotlin.collections.Map"))
            code.elseBranch()
            code.i64Const(stableNominalTypeID("kotlin.collections.LinkedHashMap"))
            code.end()
            code.localSet(tagL)
            code.localGet(2)
            code.i64Const(2)
            code.op(WasmOpcode.i64LtS)
            code.i64ExtendFromComparison()
            code.localSet(flagsL)
        }
        let countL = argumentCount + 5, iL = argumentCount + 6
        let uniqueCountL = argumentCount + 7, scanL = argumentCount + 8
        let keyL = argumentCount + 9, valueL = argumentCount + 10
        let arrNew = ctx.emittedHelperIndex(for: "kk_array_new", argumentCount: 1)
        if argumentCount >= 3 {
            // Match Native's owned, bounded prefix for valid arrays.
            // A missing input or nonpositive count produces an empty map.
            code.i64Const(0)
            code.localSet(countL)
            code.localGet(2)
            code.i64Const(0)
            code.op(WasmOpcode.i64GtS)
            code.localGet(0)
            code.i64Truthy()
            code.op(WasmOpcode.i32And)
            code.localGet(1)
            code.i64Truthy()
            code.op(WasmOpcode.i32And)
            code.openIf()
            code.localGet(2)
            code.localSet(countL)
            for param in [0, 1] {
                emitLoadAt(&code, baseLocal: param, byteOffset: L.metaOffset)
                code.localTee(iL)
                code.localGet(countL)
                code.op(WasmOpcode.i64LtS)
                code.openIf()
                code.localGet(iL)
                code.localSet(countL)
                code.end()
            }
            code.localGet(countL)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            code.i64Const(0)
            code.localSet(countL)
            code.end()
            code.end()
            for target in [keysL, valuesL] {
                code.localGet(countL)
                code.call(arrNew)
                code.localSet(target)
            }
            code.i64Const(0)
            code.localSet(iL)
            code.openBlock()
            code.openLoop()
            code.localGet(iL)
            code.localGet(countL)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
            func pushAddress(_ base: Int) {
                code.localGet(base)
                code.op(WasmOpcode.i32WrapI64)
                code.localGet(iL)
                code.op(WasmOpcode.i32WrapI64)
                code.i32Const(8)
                code.op(WasmOpcode.i32Mul)
                code.op(WasmOpcode.i32Add)
            }
            for (source, target) in [(0, keysL), (1, valuesL)] {
                pushAddress(target)
                pushAddress(source)
                code.i64Load(offset: 0)
                code.i64Store(offset: 0)
            }
            code.localGet(iL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(iL)
            code.br(0)
            code.end()
            code.end()
            emitNormalizeMapEntries(
                &code, ctx: ctx, keysL: keysL, valuesL: valuesL,
                inputCountL: countL, iL: iL, uniqueCountL: uniqueCountL,
                scanL: scanL, keyL: keyL, valueL: valueL
            )
        } else {
            for target in [keysL, valuesL] {
                code.i64Const(0)
                code.call(arrNew)
                code.localSet(target)
            }
        }
        emitMapBoxBody(
            &code, ctx: ctx,
            typeID: mapTypeID(for: name), readOnly: readOnly,
            keysLocal: keysL,
            valuesLocal: valuesL,
            countLocal: argumentCount >= 3 ? uniqueCountL : nil,
            objectLocal: boxL,
            typeIDLocal: readOnlyMapOf ? tagL : nil,
            readOnlyLocal: readOnlyMapOf ? flagsL : nil
        )
        code.localGet(boxL)
    }

    /// Compact freshly owned backing arrays in place. The read index
    /// never precedes the destination index, and both words are read before
    /// a destination write, so unread entries remain intact.
    private static func emitNormalizeMapEntries(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        keysL: Int,
        valuesL: Int,
        inputCountL: Int,
        iL: Int,
        uniqueCountL: Int,
        scanL: Int,
        keyL: Int,
        valueL: Int
    ) {
        func pushAddress(_ array: Int, _ index: Int) {
            code.localGet(array)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(index)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
        }
        code.i64Const(0)
        code.localSet(uniqueCountL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(inputCountL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        // Read the complete current pair before any in-place write.
        pushAddress(keysL, iL)
        code.i64Load(offset: 0)
        code.localSet(keyL)
        pushAddress(valuesL, iL)
        code.i64Load(offset: 0)
        code.localSet(valueL)
        code.i64Const(0)
        code.localSet(scanL)
        code.openBlock()
        code.openLoop()
        code.localGet(scanL)
        code.localGet(uniqueCountL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        pushAddress(keysL, scanL)
        code.i64Load(offset: 0)
        code.localGet(keyL)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.globalGet(ctx.thrownGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Truthy()
        code.brIf(1)
        code.localGet(scanL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(scanL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(scanL)
        code.localGet(uniqueCountL)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        pushAddress(keysL, scanL)
        code.localGet(keyL)
        code.i64Store(offset: 0)
        code.localGet(uniqueCountL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(uniqueCountL)
        code.end()
        pushAddress(valuesL, scanL)
        code.localGet(valueL)
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
    }

    static func emitMapOfPairsBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let keysL = argumentCount, valuesL = argumentCount + 1
        let iL = argumentCount + 2, pairL = argumentCount + 3, boxL = argumentCount + 4
        let tagL = argumentCount + 5, flagsL = argumentCount + 6
        let arrNew = ctx.emittedHelperIndex(for: "kk_array_new", argumentCount: 1)
        code.localGet(1)
        code.call(arrNew)
        code.localSet(keysL)
        code.localGet(1)
        code.call(arrNew)
        code.localSet(valuesL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(1)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(pairL)
        code.localGet(keysL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        emitLoadAt(&code, baseLocal: pairL, byteOffset: L.pairFirstOffset)
        code.i64Store(offset: 0)
        code.localGet(valuesL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        emitLoadAt(&code, baseLocal: pairL, byteOffset: L.pairSecondOffset)
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        emitCollectionTypeEdges(&code, ctx: ctx, edges: [
            ("kotlin.collections.MutableMap", "kotlin.collections.Map"),
            ("kotlin.collections.AbstractMutableMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.HashMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.HashMap", "kotlin.collections.AbstractMutableMap"),
            ("kotlin.collections.LinkedHashMap", "kotlin.collections.HashMap"),
            ("kotlin.collections.LinkedHashMap", "kotlin.collections.MutableMap"),
            ("kotlin.collections.MutableMap.MutableEntry", "kotlin.collections.Map.Entry"),
        ])
        // KUU-4144: `mapOf(vararg pairs)` is a mutable `LinkedHashMap` for
        // every non-empty spread on the JVM — including a single pair —
        // while a zero-pair spread shares `EmptyMap` semantics.
        let pairsReadOnly = name == "__kk_map_of_pairs"
        // Pair extraction is complete. Compact only the freshly allocated
        // backing arrays, keeping the first key and the last value for each
        // equal key. Reuse locals whose pair-copy/box/tag lifetimes are disjoint.
        let uniqueCountL = pairL, scanL = boxL, keyL = tagL, valueL = flagsL
        emitNormalizeMapEntries(
            &code, ctx: ctx, keysL: keysL, valuesL: valuesL,
            inputCountL: 1, iL: iL, uniqueCountL: uniqueCountL,
            scanL: scanL, keyL: keyL, valueL: valueL
        )
        if pairsReadOnly {
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.i64Const(stableNominalTypeID("kotlin.collections.Map"))
            code.elseBranch()
            code.i64Const(stableNominalTypeID("kotlin.collections.LinkedHashMap"))
            code.end()
            code.localSet(tagL)
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64Eq)
            code.i64ExtendFromComparison()
            code.localSet(flagsL)
        }
        emitMapBoxBody(
            &code, ctx: ctx,
            typeID: mapTypeID(for: name), readOnly: pairsReadOnly,
            keysLocal: keysL, valuesLocal: valuesL,
            countLocal: uniqueCountL, objectLocal: boxL,
            typeIDLocal: pairsReadOnly ? tagL : nil,
            readOnlyLocal: pairsReadOnly ? flagsL : nil
        )
        code.localGet(boxL)
    }

    static func emitMapFreezeBody(_ code: inout WasmCode) {
        emitStoreAtConst(
            &code, baseLocal: 0, byteOffset: L.typeIDOffset,
            value: stableNominalTypeID("kotlin.collections.Map")
        )
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset, value: 1)
        code.localGet(0)
    }

    static func emitMapIndexOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let keysL = argumentCount, countL = argumentCount + 1
        let iL = argumentCount + 2, curL = argumentCount + 3
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
        code.localSet(keysL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        code.localGet(keysL)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(-1)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(keysL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(curL)
        code.localGet(curL)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(iL)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(-1)
    }

    static func emitMapGetBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let idxL = argumentCount
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_index_of", 2)
        code.localTee(idxL)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(idxL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
    }

    static func emitMapContainsValueBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let valsL = argumentCount, countL = argumentCount + 1, iL = argumentCount + 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
        code.localSet(valsL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        code.localGet(valsL)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(valsL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0)
    }

    enum MapViewKind {
        case keys
        case values
        case entries
    }

    static func emitMapViewBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        view: MapViewKind,
        argumentCount: Int
    ) {
        let countL = argumentCount, srcL = argumentCount + 1
        let dstL = argumentCount + 2, iL = argumentCount + 3
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
        code.localSet(srcL)
        code.localGet(countL)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(dstL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(dstL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        switch view {
        case .keys:
            code.localGet(srcL)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
        case .values:
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
        case .entries:
            code.localGet(0)
            code.localGet(srcL)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_entry", 2)
        }
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        switch view {
        case .values:
            // KUU-4144: JDK `Collections$SingletonMap.values` is a
            // `Collections$SingletonSet` — a Set impl, not a List — so a
            // one-entry read-only `Map` box wraps its values snapshot with
            // `__kk_set_of` (frozen singleton). Every other `*Map$*Values`
            // is an AbstractCollection: `emptyMap().values` keeps the
            // `EmptyList`-style list, mutable maps keep the list view.
            // The `if` arms must re-push the call arguments: operands below
            // the block's entry height are not consumable inside it.
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(stableNominalTypeID("kotlin.collections.Map"))
            code.op(WasmOpcode.i64Eq)
            code.localGet(countL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.openIf(result: .i64)
            code.localGet(dstL)
            code.localGet(countL)
            emitHelperCall(&code, ctx: ctx, "__kk_set_of", 2)
            code.elseBranch()
            code.localGet(dstL)
            code.localGet(countL)
            emitHelperCall(&code, ctx: ctx, "__kk_list_of", 2)
            code.end()
        case .keys, .entries:
            code.localGet(dstL)
            code.localGet(countL)
            emitHelperCall(&code, ctx: ctx, "__kk_set_of", 2)
        }
    }

    static func emitMutableMapPutBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let keysL = argumentCount, valsL = argumentCount + 1
        let countL = argumentCount + 2, capL = argumentCount + 3
        let idxL = argumentCount + 4, iL = argumentCount + 5
        let newKeysL = argumentCount + 6, newValsL = argumentCount + 7
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_index_of", 2)
        code.localSet(idxL)
        code.localGet(idxL)
        code.i64Const(0)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
        code.localSet(valsL)
        code.localGet(valsL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(idxL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(iL)
        code.localGet(valsL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(idxL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(2)
        code.i64Store(offset: 0)
        code.localGet(iL)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
        code.localSet(keysL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
        code.localSet(valsL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        emitLoadAt(&code, baseLocal: keysL, byteOffset: L.metaOffset)
        code.localSet(capL)
        code.localGet(countL)
        code.localGet(capL)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(capL)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localGet(capL)
        code.op(WasmOpcode.i64Eqz)
        code.i64ExtendFromComparison()
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localSet(capL)
        code.localGet(capL)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(newKeysL)
        code.localGet(capL)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(newValsL)
        code.i64Const(0)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        for dst in [newKeysL, newValsL] {
            code.localGet(dst)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.localGet(dst == newKeysL ? keysL : valsL)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.i64Store(offset: 0)
        }
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(newKeysL)
        code.localSet(keysL)
        code.localGet(newValsL)
        code.localSet(valsL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset, valueLocal: keysL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset, valueLocal: valsL)
        code.end()
        code.localGet(keysL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(countL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(1)
        code.i64Store(offset: 0)
        code.localGet(valsL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(countL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(2)
        code.i64Store(offset: 0)
        code.localGet(countL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(countL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset, valueLocal: countL)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
        code.i64Const(L.nullSentinel)
    }

    static func emitMutableMapRemoveBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let keysL = argumentCount, valsL = argumentCount + 1
        let countL = argumentCount + 2, idxL = argumentCount + 3
        let iL = argumentCount + 4, oldL = argumentCount + 5
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_index_of", 2)
        code.localSet(idxL)
        code.localGet(idxL)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapKeysOffset)
        code.localSet(keysL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapValuesOffset)
        code.localSet(valsL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        code.localGet(valsL)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(idxL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(oldL)
        code.localGet(idxL)
        code.localSet(iL)
        code.openBlock()
        code.openLoop()
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        for arr in [keysL, valsL] {
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(iL)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.i64Store(offset: 0)
        }
        code.localGet(iL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iL)
        code.br(0)
        code.end()
        code.end()
        code.localGet(countL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(countL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset, valueLocal: countL)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
        code.localGet(oldL)
    }

    static func emitMutableMapEntrySetValueBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let oldL = argumentCount, mapL = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairMapRefOffset)
        code.localSet(mapL)
        code.localGet(mapL)
        code.i64Const(0)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairSecondOffset)
        code.localSet(oldL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.pairSecondOffset, valueLocal: 1)
        code.localGet(oldL)
        code.elseBranch()
        code.localGet(mapL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairMapKeyOffset)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_mutable_map_put", 3)
        code.localSet(oldL)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.pairSecondOffset, valueLocal: 1)
        code.localGet(oldL)
        code.end()
    }

    /// `(map) -> iterator box` {container@16, index@24, expected@32} — the
    /// iterator shares the list-iterator layout; the type ID decides whether
    /// `next` yields keys (`__kk_map_iterator`) or entry boxes (`__kk_mutable_*`).
    static func emitMapIteratorBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        name: String,
        argumentCount: Int
    ) {
        let objL = argumentCount
        code.i64Const(5)
        code.i64Const(
            name == "__kk_mutable_map_iterator"
                ? L.mutableMapIteratorTypeID : L.mapIteratorTypeID
        )
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objL)
        emitStoreAt(&code, baseLocal: objL, byteOffset: L.listArrayOffset, valueLocal: 0)
        emitStoreAtConst(&code, baseLocal: objL, byteOffset: L.listCountOffset, value: 0)
        emitAddress(&code, baseLocal: objL, byteOffset: L.listFlagsOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
        code.i64Const(L.modCountShift)
        code.op(WasmOpcode.i64ShrU)
        code.i64Store(offset: 0)
        emitIteratorItableRegistration(
            &code, ctx: ctx, objectLocal: objL,
            hasNextHelper: name == "__kk_mutable_map_iterator"
                ? "__kk_mutable_map_iterator_hasNext" : "__kk_map_iterator_hasNext",
            nextHelper: name == "__kk_mutable_map_iterator"
                ? "__kk_mutable_map_iterator_next" : "__kk_map_iterator_next"
        )
        code.localGet(objL)
    }

    /// Registers the `kotlin.collections.Iterator` itable (ifaceSlot 0:
    /// `hasNext`/`next` bound to the iterator's *specialized* helpers — the
    /// generic `kk_iterator_*` dispatchers resolve through this table and
    /// would recurse if registered here) on the object in `objectLocal`.
    static func emitIteratorItableRegistration(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        objectLocal: Int,
        hasNextHelper: String,
        nextHelper: String
    ) {
        let regIface = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_iface", argumentCount: 3
        )
        let regMethod = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_method", argumentCount: 4
        )
        code.localGet(objectLocal)
        code.i64Const(stableNominalTypeID("kotlin.collections.Iterator"))
        code.i64Const(0)
        code.call(regIface)
        code.op(WasmOpcode.drop)
        for (slot, helper) in [(0, hasNextHelper), (1, nextHelper)] {
            code.localGet(objectLocal)
            code.i64Const(0)
            code.i64Const(Int64(slot))
            code.i64Const(Int64(ctx.module.tableSlot(
                forFunction: ctx.emittedHelperIndex(for: helper, argumentCount: 1)
            )))
            code.call(regMethod)
            code.op(WasmOpcode.drop)
        }
    }

    /// The receiver may be ANY Iterator implementation: raw list/set/map
    /// iterator boxes (whose itables point at the specialized helpers) or a
    /// Kotlin-defined iterator object (anonymous `object : MutableIterator`
    /// like the `keys`/`values` view adapters). Probing the raw layout here
    /// would read past foreign objects, so always route through the object's
    /// registered `kotlin.collections.Iterator` itable entry instead.
    static func emitGenericIteratorDispatch(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        methodSlot: Int64
    ) {
        // call_indirect args first (the receiver), then the funcref index.
        // A lookup miss yields table index 0 — trap rather than invoke an
        // unrelated funcref (native's kk_dispatch_error equivalent).
        code.localGet(0)
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.collections.Iterator"))
        code.i64Const(methodSlot)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(1)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(1)))
    }

    /// function-value box. An already-object value (another box or a Kotlin
    /// callable object) passes through unchanged — mirroring the idempotent
    /// boxing of the native `runtimeCreateFunctionValue`. `kk_lambda_*` and
    /// adapter symbols arrive as funcref table indices, which stay below the
    /// dataStart heap bound.
    static func emitFunctionCreateBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        arity: Int
    ) {
        code.localGet(0)
        code.i64Const(L.dataStart)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(6)
        code.i64Const(L.functionValueTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(2)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.functionFnIdxOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: 2, byteOffset: L.functionClosureOffset, valueLocal: 1)
        emitStoreAtConst(&code, baseLocal: 2, byteOffset: L.functionArityOffset, value: Int64(arity))
        let invokeName = arity == 0 ? "kk_function_invoke_0"
            : arity == 1 ? "kk_function_invoke"
            : "kk_function_invoke_\(arity)"
        code.localGet(2)
        code.i64Const(stableNominalTypeID("kotlin.Function.Function\(arity)"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_iface", 3)
        code.op(WasmOpcode.drop)
        code.localGet(2)
        code.i64Const(0)
        code.i64Const(0)
        code.i64Const(Int64(ctx.module.tableSlot(
            forFunction: ctx.emittedHelperIndex(for: invokeName, argumentCount: arity + 1)
        )))
        emitHelperCall(&code, ctx: ctx, "kk_object_register_itable_method", 4)
        code.op(WasmOpcode.drop)
        code.localGet(2)
    }

    /// parameters. Three shapes resolve to two call_indirect signatures:
    ///   - box → `fn(closure, args...)`   (closure-first ABI)
    ///   - callable object → `invoke(obj, args...)` via the FunctionN itable
    ///     (same signature — the receiver occupies the first slot)
    ///   - raw funcref index → `fn(args...)` (flat ABI, no closure)
    /// `fnObj < dataStart` distinguishes table indices from heap pointers.
    static func emitFunctionInvokeBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        valueArity: Int
    ) {
        let fnIdxLocal = valueArity + 1
        let argLocal = valueArity + 2
        code.localGet(0)
        code.i64Const(0)
        code.op(WasmOpcode.i64Eq)
        code.localGet(0)
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "")
        emitHelperCall(&code, ctx: ctx, "__kk_null_pointer_exception_new_message", 1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(L.dataStart)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        for arg in 0..<valueArity {
            code.localGet(1 + arg)
        }
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(valueArity)))
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.functionValueTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.functionClosureOffset)
        code.localSet(argLocal)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.functionFnIdxOffset)
        code.localSet(fnIdxLocal)
        code.localGet(argLocal)
        for arg in 0..<valueArity {
            code.localGet(1 + arg)
        }
        code.localGet(fnIdxLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(valueArity + 1)))
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        code.i64Const(stableNominalTypeID("kotlin.Function.Function\(valueArity)"))
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
        code.localTee(fnIdxLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Invalid function value")
        emitHelperCall(&code, ctx: ctx, "__kk_throwable_new_message", 1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(0)
        for arg in 0..<valueArity {
            code.localGet(1 + arg)
        }
        code.localGet(fnIdxLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.callIndirect(ctx.module.funcTypeIndex(.i64Signature(valueArity + 1)))
    }

    static func emitFunctionValueResolveBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        wantClosure: Bool
    ) {
        code.localGet(0)
        code.i64Const(L.dataStart)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        if wantClosure {
            code.i64Const(0)
        } else {
            code.localGet(0)
        }
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.functionValueTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitLoadAt(
            &code, baseLocal: 0,
            byteOffset: wantClosure ? L.functionClosureOffset : L.functionFnIdxOffset
        )
        code.op(WasmOpcode.return)
        code.end()
        if wantClosure {
            code.localGet(0)
            code.op(WasmOpcode.return)
        }
        for arity in 0...6 {
            code.localGet(0)
            code.i64Const(stableNominalTypeID("kotlin.Function.Function\(arity)"))
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_itable_lookup", 3)
            code.localTee(1)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.elseBranch()
            code.localGet(1)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.i64Const(0)
    }

    static func emitMapIteratorNextBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let containerL = argumentCount, indexL = argumentCount + 1
        let keyL = argumentCount + 2, countL = argumentCount + 3
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(containerL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        emitLoadAt(&code, baseLocal: containerL, byteOffset: L.mapFlagsOffset)
        code.i64Const(L.modCountShift)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_concurrent_modification_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: containerL, byteOffset: L.mapCountOffset)
        code.localSet(countL)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localTee(indexL)
        code.localGet(countL)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_no_such_element_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: containerL, byteOffset: L.mapKeysOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(indexL)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localSet(keyL)
        emitAddress(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localGet(indexL)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.mutableMapIteratorTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(containerL)
        code.localGet(keyL)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_entry", 2)
        code.elseBranch()
        code.localGet(keyL)
        code.end()
    }

    static func emitMapEntryNewBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let objL = argumentCount
        code.i64Const(6)
        code.i64Const(stableNominalTypeID("kotlin.collections.MutableMap.MutableEntry"))
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objL)
        emitStoreAt(&code, baseLocal: objL, byteOffset: L.pairFirstOffset, valueLocal: 1)
        emitStoreAt(&code, baseLocal: objL, byteOffset: L.pairMapRefOffset, valueLocal: 0)
        emitStoreAt(&code, baseLocal: objL, byteOffset: L.pairMapKeyOffset, valueLocal: 1)
        emitAddress(&code, baseLocal: objL, byteOffset: L.pairSecondOffset)
        code.localGet(0)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_map_get", 2)
        code.i64Store(offset: 0)
        emitCollectionItableRegistrations(&code, ctx: ctx, objectLocal: objL, set: false, entry: true)
        emitCollectionTypeEdges(&code, ctx: ctx, edges: [
            ("kotlin.collections.MutableMap.MutableEntry", "kotlin.collections.Map.Entry")
        ])
        code.localGet(objL)
    }
}
