import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitListIndexOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let arr = argumentCount
        let count = argumentCount + 1
        let i = argumentCount + 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(arr)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.localSet(count)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(count)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(arr)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "kk_array_get_inbounds", 2)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(i)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(-1)
    }

    static func emitListLastIndexOfBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let arr = argumentCount
        let i = argumentCount + 1
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(arr)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.brIf(1)
        code.localGet(arr)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "kk_array_get_inbounds", 2)
        code.localGet(1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.localGet(i)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(-1)
    }

    static func emitJoinToStringBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let res = argumentCount
        let i = argumentCount + 1
        let count = argumentCount + 2
        let arr = argumentCount + 3
        let sepObj = argumentCount + 4
        let postObj = argumentCount + 5
        for (arg, fallback) in [(1, ", "), (2, ""), (3, "")] {
            code.localGet(arg)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, fallback)
            code.elseBranch()
            code.localGet(arg)
            code.end()
            code.localSet(arg == 1 ? sepObj : (arg == 2 ? res : postObj))
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        code.localSet(arr)
        emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        code.localSet(count)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(count)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(i)
        code.i64Const(0)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        code.localGet(res)
        code.localGet(sepObj)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.end()
        code.localGet(res)
        code.localGet(arr)
        code.localGet(i)
        emitHelperCall(&code, ctx: ctx, "kk_array_get_inbounds", 2)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localSet(res)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(res)
        code.localGet(postObj)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
    }

    /// Allocates the list box `object_new(3, typeID)` and fills
    /// slot2=backing array, slot3=count, slot4=flags (bit0 = read-only).
    static func emitListBoxBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        typeID: Int64,
        readOnly: Bool,
        arrayLocal: Int,
        countLocal: Int?,
        objectLocal: Int,
        listItables: Bool = true,
        typeIDLocal: Int? = nil,
        readOnlyLocal: Int? = nil
    ) {
        // Slots 0/1 are object metadata; slots 2/3/4 hold array, count, flags.
        // `mutableListOf()`/`listOf()` arrive as (0, 0) — substitute a real
        // zero-length array so `meta@-8` reads stay in bounds for `add`.
        code.localGet(arrayLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(arrayLocal)
        code.end()
        code.i64Const(5)
        if let typeIDLocal {
            code.localGet(typeIDLocal)
        } else {
            code.i64Const(typeID)
        }
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(objectLocal)
        emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.listArrayOffset, valueLocal: arrayLocal)
        if let countLocal {
            emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.listCountOffset, valueLocal: countLocal)
        } else {
            emitStoreAtConst(&code, baseLocal: objectLocal, byteOffset: L.listCountOffset, value: 0)
        }
        if let readOnlyLocal {
            emitStoreAt(&code, baseLocal: objectLocal, byteOffset: L.listFlagsOffset, valueLocal: readOnlyLocal)
        } else {
            emitStoreAtConst(
                &code, baseLocal: objectLocal, byteOffset: L.listFlagsOffset,
                value: readOnly ? 1 : 0
            )
        }
        emitIterableItableRegistration(&code, ctx: ctx, objectLocal: objectLocal)
        if listItables {
            emitListItableRegistrations(&code, ctx: ctx, objectLocal: objectLocal)
        }
    }

    /// `kotlin.collections.MutableList` (iface slot 4) itables on a list box.
    /// Method slots follow the pinned source-dispatch table in
    /// `LayoutSynthesis.orderedOwnMethods` — unregistered slots stay 0 so a
    /// miss traps at the call site rather than misdispatching.
    private static func emitListItableRegistrations(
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
        reg("kotlin.collections.List", slot: 3)
        method(3, 0, "__kk_list_get", arity: 2)
        method(3, 3, "kk_list_iterator", arity: 1)
        method(3, 4, "__kk_list_is_empty", arity: 1)
        method(3, 5, "kk_list_iterator", arity: 1)
        method(3, 6, "__kk_list_index_of", arity: 2)
        method(3, 7, "__kk_list_last_index_of", arity: 2)
        method(3, 9, "__kk_list_size", arity: 1)
        reg("kotlin.collections.MutableList", slot: 4)
        method(4, 1, "__kk_wasm_mutable_list_set_storage", arity: 3)
        method(4, 2, "__kk_wasm_mutable_list_add_storage", arity: 2)
        method(4, 3, "__kk_wasm_mutable_list_add_at_storage", arity: 3)
        method(4, 6, "__kk_wasm_mutable_list_remove_at_storage", arity: 2)
        method(4, 8, "__kk_wasm_mutable_list_clear_storage", arity: 1)
    }

    static func emitIterableItableRegistration(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        objectLocal: Int,
        iteratorHelper: String = "kk_list_iterator",
        interfaces: [(String, Int64)] = [
            ("kotlin.collections.Iterable", 0),
            ("kotlin.sequences.Sequence", 1),
            ("kotlin.collections.MutableIterable", 2),
        ]
    ) {
        let regIface = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_iface", argumentCount: 3
        )
        let regMethod = ctx.emittedHelperIndex(
            for: "kk_object_register_itable_method", argumentCount: 4
        )
        let iteratorSlot = Int64(ctx.module.tableSlot(
            forFunction: ctx.emittedHelperIndex(for: iteratorHelper, argumentCount: 1)
        ))
        for (fqName, ifaceSlot) in interfaces {
            code.localGet(objectLocal)
            code.i64Const(stableNominalTypeID(fqName))
            code.i64Const(ifaceSlot)
            code.call(regIface)
            code.op(WasmOpcode.drop)
            code.localGet(objectLocal)
            code.i64Const(ifaceSlot)
            code.i64Const(0)
            code.i64Const(iteratorSlot)
            code.call(regMethod)
            code.op(WasmOpcode.drop)
        }
    }

    static func emitListGetBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        throwsIndexError: Bool = false
    ) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(argumentCount)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        code.localGet(argumentCount)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        if throwsIndexError {
            emitLiteralString(&code, ctx: ctx, "index: ")
            code.localGet(1)
            code.i64Const(14) // raw signed Int text, not an erased reference
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, ", size: ")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localGet(argumentCount)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
        } else {
            // Ordinary ArrayList uses IndexOutOfBoundsException with the
            // index and length. Other storage tags retain their old route.
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(L.arrayListTypeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Index ")
            code.localGet(1)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, " out of bounds for length ")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.localGet(argumentCount)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
            code.end()
            code.i64Const(1)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
        }
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(argumentCount + 1)
        code.localGet(argumentCount + 1)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
    }

    static func emitListFreezeOrReadOnlyBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        freeze: Bool
    ) {
        // Like Native, a non-list is unchanged by freeze and has no local
        // read-only flag. The list box may itself be a view.
        code.localGet(0)
        code.globalGet(ctx.dataEndGlobal)
        code.op(WasmOpcode.i64GeU)
        code.localGet(0)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64LtU)
        code.op(WasmOpcode.i32And)
        code.openIf()
        for (index, typeID) in [L.listTypeID, L.arrayListTypeID, L.listViewTypeID].enumerated() {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(typeID)
            code.op(WasmOpcode.i64Eq)
            if index != 0 { code.op(WasmOpcode.i32Or) }
        }
        code.openIf()
        if freeze {
            emitAddress(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64Or)
            code.i64Store(offset: 0)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64And)
            code.op(WasmOpcode.return)
        }
        code.end()
        code.end()
        if freeze {
            code.localGet(0)
        } else {
            code.i64Const(0)
        }
    }

    static func emitEffectiveListReadOnly(_ code: inout WasmCode) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.openIf(result: .i64)
        code.i64Const(1)
        code.elseBranch()
        // Sublist boxes retain the root (also for nested sublists). Consult
        // it at the write, since the view could predate the freeze.
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listParentOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: UInt64(L.listFlagsOffset))
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.end()
    }

    static func emitMutableListSetBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        emitEffectiveListReadOnly(&code)
        code.i64Truthy()
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_index_out_of_bounds_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)

        // A live sublist's backing pointer is already shifted to its window.
        // Replacing a slot leaves the parent's structural version unchanged.
        let address = argumentCount
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localGet(1)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localTee(address)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 0)
        code.localGet(address)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(2)
        code.i64Store(offset: 0)
    }

    private static func emitInsertionBoundsCheck(_ code: inout WasmCode, ctx: WasmModuleContext, count: Int) {
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        code.localGet(count)
        code.op(WasmOpcode.i64GtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Index: ")
        code.localGet(1)
        code.i64Const(14)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ", Size: ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(count)
        code.i64Const(14)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_index_out_of_bounds_exception_new_message", 1)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    static func emitMutableListAddAllBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        indexed: Bool
    ) {
        let iterator = argumentCount, snapshot = iterator + 1, element = snapshot + 1
        let incoming = element + 1, oldCount = incoming + 1, newCount = oldCount + 1
        let target = newCount + 1, grown = target + 1
        func returnIfThrown() {
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        func rejectReadOnly() {
            emitEffectiveListReadOnly(&code)
            code.i64Truthy()
            code.openIf()
            emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
        func address(_ local: Int, after index: Int?) {
            code.localGet(local)
            if let index {
                code.localGet(index)
                code.i64Const(8)
                code.op(WasmOpcode.i64Mul)
                code.op(WasmOpcode.i64Add)
            }
            code.op(WasmOpcode.i32WrapI64)
        }
        func copy(_ destination: Int, after destIndex: Int? = nil, from source: Int, skipping sourceIndex: Int? = nil, count: Int) {
            address(destination, after: destIndex)
            address(source, after: sourceIndex)
            code.localGet(count)
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i32WrapI64)
            code.memoryCopy()
        }

        rejectReadOnly()
        if indexed {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.localSet(oldCount)
            emitInsertionBoundsCheck(&code, ctx: ctx, count: oldCount)
        }
        emitViewMutationGuard(&code, ctx: ctx)
        // Obtain the complete source snapshot before touching the receiver.
        // This preserves self-add, aliases, and Iterator exceptions.
        // An existing sublist must be checked before its iterator captures
        // the window; its stored count/epoch alone does not identify staleness.
        code.localGet(indexed ? 2 : 1)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_view_check", 1)
        code.op(WasmOpcode.drop)
        returnIfThrown()
        code.localGet(indexed ? 2 : 1)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        code.localSet(iterator)
        returnIfThrown()
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_array_list_of", 2)
        code.localSet(snapshot)
        code.openBlock()
        code.openLoop()
        code.localGet(iterator)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        code.localSet(element)
        returnIfThrown()
        code.localGet(element)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(iterator)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        code.localSet(element)
        returnIfThrown()
        code.localGet(snapshot)
        code.localGet(element)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_mutable_list_add_storage", 2)
        code.op(WasmOpcode.drop)
        code.br(0)
        code.end()
        code.end()
        rejectReadOnly()
        emitLoadAt(&code, baseLocal: snapshot, byteOffset: L.listCountOffset)
        code.localSet(incoming)
        if indexed {
            code.localGet(incoming)
            code.i64Truthy()
            code.openIf()
            // User iterator callbacks may have changed the root while
            // providing the elements. Never use an index outside the live root.
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.localSet(oldCount)
            emitInsertionBoundsCheck(&code, ctx: ctx, count: oldCount)
            code.end()
        }
        // JVM ArrayList increments its structural version on every completed
        // addAll call, including an empty source that returns false.
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.localGet(incoming)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localTee(oldCount)
        code.localGet(incoming)
        code.op(WasmOpcode.i64Add)
        code.localSet(newCount)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localTee(target)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: target, byteOffset: L.metaOffset)
        code.end()
        code.localGet(newCount)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.localGet(newCount)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(grown)
        copy(grown, from: target, count: oldCount)
        code.localGet(grown)
        code.localSet(target)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset, valueLocal: target)
        code.end()
        if indexed {
            // The snapshot is finished. Shift the live tail once using the
            // overlap-safe Wasm memory.copy, then fill the new gap.
            code.localGet(1)
            code.localGet(incoming)
            code.op(WasmOpcode.i64Add)
            code.localSet(grown)
            code.localGet(oldCount)
            code.localGet(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(oldCount)
            copy(target, after: grown, from: target, skipping: 1, count: oldCount)
        }
        emitLoadAt(&code, baseLocal: snapshot, byteOffset: L.listArrayOffset)
        code.localSet(snapshot)
        copy(target, after: indexed ? 1 : oldCount, from: snapshot, count: incoming)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listCountOffset, valueLocal: newCount)
        code.i64Const(1)
    }

    static func emitMutableListRemoveAtBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let count = argumentCount, address = count + 1, removed = address + 1, tailBytes = removed + 1
        emitEffectiveListReadOnly(&code)
        code.i64Truthy()
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(count)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(1)
        code.localGet(count)
        code.op(WasmOpcode.i64GeS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_index_out_of_bounds_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitViewMutationGuard(&code, ctx: ctx)

        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localGet(1)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.localSet(address)
        emitLoadAt(&code, baseLocal: address, byteOffset: 0)
        code.localSet(removed)
        code.localGet(count)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localTee(count)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.localSet(tailBytes)

        emitAddress(&code, baseLocal: address, byteOffset: 0)
        emitAddress(&code, baseLocal: address, byteOffset: 8)
        code.localGet(tailBytes)
        code.op(WasmOpcode.i32WrapI64)
        code.memoryCopy()
        code.localGet(address)
        code.localGet(tailBytes)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Const(0)
        code.i64Store(offset: 0)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listCountOffset, valueLocal: count)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.localGet(removed)
    }

    static func emitMutableListClearBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        emitEffectiveListReadOnly(&code)
        code.i64Truthy()
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitViewMutationGuard(&code, ctx: ctx)

        let count = argumentCount
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localTee(count)
        code.i64Truthy()
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(0)
        code.localGet(count)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.truncSatPrefix)
        code.u(WasmOpcode.memoryFillSubopcode)
        code.u(0)
        emitStoreAtConst(&code, baseLocal: 0, byteOffset: L.listCountOffset, value: 0)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.end()
        code.i64Const(0)
    }

    static func emitMutableListAddBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int,
        indexed: Bool = false
    ) {
        let countLocal = argumentCount
        let arrLocal = argumentCount + 1
        let capLocal = argumentCount + 2
        let newArrLocal = argumentCount + 3
        let iLocal = argumentCount + 4
        if indexed {
            emitEffectiveListReadOnly(&code)
            code.i64Truthy()
        } else {
            emitViewMutationGuard(&code, ctx: ctx)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64And)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
        }
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(countLocal)
        if indexed {
            emitInsertionBoundsCheck(&code, ctx: ctx, count: countLocal)
            emitViewMutationGuard(&code, ctx: ctx)
        }
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(arrLocal)
        // A null backing pointer means capacity 0 — the grow path below
        // allocates; reading `meta@-8` off 0 would trap.
        code.localGet(arrLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(0)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: arrLocal, byteOffset: L.metaOffset)
        code.end()
        code.localSet(capLocal)
        code.localGet(countLocal)
        code.localGet(capLocal)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(capLocal)
        code.i64Const(2)
        code.op(WasmOpcode.i64Mul)
        code.localGet(capLocal)
        code.op(WasmOpcode.i64Eqz)
        code.i64ExtendFromComparison()
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(newArrLocal)
        code.i64Const(0)
        code.localSet(iLocal)
        code.openBlock()
        code.openLoop()
        code.localGet(iLocal)
        code.localGet(countLocal)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(newArrLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(arrLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(iLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iLocal)
        code.br(0)
        code.end()
        code.end()
        code.localGet(newArrLocal)
        code.localSet(arrLocal)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset, valueLocal: newArrLocal)
        code.end()
        if indexed {
            code.localGet(arrLocal)
            code.localGet(1)
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i64Add)
            code.localSet(iLocal)
            code.localGet(1)
            code.localGet(countLocal)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitAddress(&code, baseLocal: iLocal, byteOffset: 8)
            emitAddress(&code, baseLocal: iLocal, byteOffset: 0)
            code.localGet(countLocal)
            code.localGet(1)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i32WrapI64)
            code.memoryCopy()
            code.end()
            emitAddress(&code, baseLocal: iLocal, byteOffset: 0)
        } else {
            code.localGet(arrLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(countLocal)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
        }
        code.localGet(indexed ? 2 : 1)
        code.i64Store(offset: 0)
        code.localGet(countLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(countLocal)
        emitStoreAt(&code, baseLocal: 0, byteOffset: L.listCountOffset, valueLocal: countLocal)
        emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(indexed ? 0 : 1)
    }

    /// `(list) -> List`: snapshot copy — new backing array with capacity =
    /// count so later appends can't mutate the view.
    static func emitListToListBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let countLocal = argumentCount
        let srcArrLocal = argumentCount + 1
        let newArrLocal = argumentCount + 2
        let iLocal = argumentCount + 3
        let objLocal = argumentCount + 4
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localSet(countLocal)
        code.localGet(countLocal)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(newArrLocal)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(srcArrLocal)
        code.i64Const(0)
        code.localSet(iLocal)
        code.openBlock()
        code.openLoop()
        code.localGet(iLocal)
        code.localGet(countLocal)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(newArrLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(srcArrLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(iLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(iLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(iLocal)
        code.br(0)
        code.end()
        code.end()
        emitListBoxBody(
            &code, ctx: ctx,
            typeID: L.listTypeID, readOnly: true,
            arrayLocal: newArrLocal, countLocal: countLocal, objectLocal: objLocal
        )
        code.localGet(objLocal)
    }

    enum PrimArrayElemConv {
        case raw
        case mask(Int64)
        case boxDouble
        case boxFloat
        case byTypeTag
    }

    static func emitPrimArrayToListBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        conv: PrimArrayElemConv,
        mutable: Bool,
        view: Bool,
        argumentCount: Int
    ) {
        let len = argumentCount, dst = argumentCount + 1
        let i = argumentCount + 2, obj = argumentCount + 3
        let convSel = argumentCount + 4, maskL = argumentCount + 5
        let v = argumentCount + 6
        emitLoadMetaBody(&code)
        code.localSet(len)
        if view, case .raw = conv {
            emitListBoxBody(
                &code, ctx: ctx,
                typeID: L.listTypeID, readOnly: true,
                arrayLocal: 0, countLocal: len, objectLocal: obj
            )
            code.localGet(obj)
            return
        }
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(dst)
        if case .byTypeTag = conv {
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.localSet(convSel)
            for (fq, sel) in [
                ("kotlin.DoubleArray", Int64(4)),
                ("kotlin.FloatArray", Int64(5)),
                ("kotlin.UByteArray", Int64(1)),
                ("kotlin.UShortArray", Int64(2)),
                ("kotlin.UIntArray", Int64(3)),
            ] {
                code.localGet(convSel)
                code.i64Const(stableNominalTypeID(fq))
                code.op(WasmOpcode.i64Eq)
                code.openIf(result: .i64)
                code.i64Const(sel)
                code.elseBranch()
            }
            code.i64Const(0)
            for _ in 0..<5 { code.end() }
            code.localSet(convSel)
            code.localGet(convSel)
            code.i64Const(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.i64Const(0xFF)
            code.elseBranch()
            code.localGet(convSel)
            code.i64Const(2)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.i64Const(0xFFFF)
            code.elseBranch()
            code.i64Const(0xFFFF_FFFF)
            code.end()
            code.end()
            code.localSet(maskL)
        }
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(len)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(dst)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        switch conv {
        case .raw:
            break
        case let .mask(bits):
            code.i64Const(bits)
            code.op(WasmOpcode.i64And)
        case .boxDouble:
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_double", 1)
        case .boxFloat:
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_float", 1)
        case .byTypeTag:
            code.localSet(v)
            code.localGet(convSel)
            code.i64Const(4)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.localGet(v)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_double", 1)
            code.elseBranch()
            code.localGet(convSel)
            code.i64Const(5)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.localGet(v)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_float", 1)
            code.elseBranch()
            code.localGet(convSel)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.openIf(result: .i64)
            code.localGet(v)
            code.localGet(maskL)
            code.op(WasmOpcode.i64And)
            code.elseBranch()
            code.localGet(v)
            code.end()
            code.end()
            code.end()
        }
        code.i64Store(offset: 0)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        emitListBoxBody(
            &code, ctx: ctx,
            typeID: mutable ? L.arrayListTypeID : L.listTypeID,
            readOnly: !mutable,
            arrayLocal: dst, countLocal: len, objectLocal: obj
        )
        code.localGet(obj)
    }

    static func emitPrimArrayCopyBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let len = argumentCount, dst = argumentCount + 1
        let i = argumentCount + 2, tid = argumentCount + 3
        emitLoadMetaBody(&code)
        code.localSet(len)
        code.localGet(len)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(dst)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.localSet(tid)
        emitStoreAt(&code, baseLocal: dst, byteOffset: L.typeIDOffset, valueLocal: tid)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(len)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(dst)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.i64Store(offset: 0)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(dst)
    }

    static func emitListIteratorNextBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let listLocal = argumentCount
        let countLocal = argumentCount + 1
        let indexLocal = argumentCount + 2
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localSet(listLocal)
        emitLoadAt(&code, baseLocal: listLocal, byteOffset: L.listCountOffset)
        code.localSet(countLocal)
        // CME: expected modCount (@32) vs the source's live modCount —
        // catches structural mutations including add+remove pairs that a
        // count compare would miss (JVM checkForComodification parity).
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.localGet(listLocal)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_modcount", 1)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_concurrent_modification_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localTee(indexLocal)
        code.localGet(countLocal)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_no_such_element_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: listLocal, byteOffset: L.listArrayOffset)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(indexLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        emitAddress(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localGet(indexLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
    }

    /// epoch in the flag word's high bits. Mirrors JVM `modCount++` — called
    /// by every count-changing mutator but not by `set` (non-structural).
    static func emitBumpModCount(
        _ code: inout WasmCode,
        baseLocal: Int,
        byteOffset: Int64
    ) {
        emitAddress(&code, baseLocal: baseLocal, byteOffset: byteOffset)
        emitLoadAt(&code, baseLocal: baseLocal, byteOffset: byteOffset)
        code.i64Const(1 << L.modCountShift)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
    }

    static func emitListModCountBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(L.modCountShift)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listParentOffset)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_modcount", 1)
    }

    static func emitViewCheckBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        code.localGet(0)
        code.i64Const(L.dataStart)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listParentOffset)
        code.localSet(argumentCount)
        code.localGet(argumentCount)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_modcount", 1)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listExpectedModOffset)
        code.op(WasmOpcode.i64Ne)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_concurrent_modification_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(1)
        code.op(WasmOpcode.return)
        code.end()
        code.i64Const(0)
    }

    static func emitViewStaleCheck(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        thrownReturn: Int64
    ) {
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_view_check", 1)
        code.op(WasmOpcode.i32WrapI64)
        code.openIf()
        code.i64Const(thrownReturn)
        code.op(WasmOpcode.return)
        code.end()
    }

    /// Preamble for structural mutators on possibly-view receivers. A stale
    /// view throws CME; a live view throws UOE — window add/remove cannot
    /// write through to the root parent's count or growth, so failing hard
    /// is honest while read/`set` paths stay JVM-compatible.
    private static func emitViewMutationGuard(
        _ code: inout WasmCode,
        ctx: WasmModuleContext
    ) {
        emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    static func emitListSubListBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        argumentCount: Int
    ) {
        let rootL = argumentCount, expectedL = argumentCount + 1
        let boxL = argumentCount + 2
        emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
        code.localGet(1)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        code.localGet(2)
        code.op(WasmOpcode.i64LtS)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_index_out_of_bounds_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        code.localGet(1)
        code.localGet(2)
        code.op(WasmOpcode.i64GtS)
        code.openIf()
        emitHelperCall(&code, ctx: ctx, "__kk_illegal_argument_exception_new", 0)
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
        code.i64Const(L.listViewTypeID)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listParentOffset)
        code.elseBranch()
        code.localGet(0)
        code.end()
        code.localSet(rootL)
        code.localGet(rootL)
        emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_modcount", 1)
        code.localSet(expectedL)
        // box = object_new(6, viewTypeID) — offsets up to 48 need 6 slots.
        code.i64Const(6)
        code.i64Const(L.listViewTypeID)
        emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
        code.localSet(boxL)
        emitAddress(&code, baseLocal: boxL, byteOffset: L.listArrayOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
        code.localGet(1)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.i64Store(offset: 0)
        emitAddress(&code, baseLocal: boxL, byteOffset: L.listCountOffset)
        code.localGet(2)
        code.localGet(1)
        code.op(WasmOpcode.i64Sub)
        code.i64Store(offset: 0)
        emitAddress(&code, baseLocal: boxL, byteOffset: L.listFlagsOffset)
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
        code.i64Const(0xFF)
        code.op(WasmOpcode.i64And)
        code.i64Const(L.listViewFlag)
        code.op(WasmOpcode.i64Or)
        code.i64Store(offset: 0)
        emitStoreAt(&code, baseLocal: boxL, byteOffset: L.listParentOffset, valueLocal: rootL)
        emitStoreAt(&code, baseLocal: boxL, byteOffset: L.listExpectedModOffset, valueLocal: expectedL)
        emitIterableItableRegistration(&code, ctx: ctx, objectLocal: boxL)
        emitListItableRegistrations(&code, ctx: ctx, objectLocal: boxL)
        code.localGet(boxL)
    }
}
