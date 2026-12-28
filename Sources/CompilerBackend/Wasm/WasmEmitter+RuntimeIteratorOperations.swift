import Foundation
import CompilerCore

extension WasmRuntimeHelpers {
    static func emitThrow(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        ctorName: String,
        argumentCount: Int = 1
    ) {
        code.call(ctx.emittedHelperIndex(for: ctorName, argumentCount: argumentCount))
        code.globalSet(ctx.thrownGlobal)
        code.i64Const(0)
        code.op(WasmOpcode.return)
    }

    static func emitReturnIfThrown(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.globalGet(ctx.thrownGlobal)
        code.i64Truthy()
        code.openIf()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    enum IterCollectMode {
        case toMutableList, toMutableSet, toHashSet, toSet
        case take, drop, reversed, distinct, flatten, filterNotNull
        case zipWithNext, withIndex, unzip, chunked, zip
        case sorted, sortedDesc, sortedWith, sortedBy, sortedByDesc
    }

    static func emitNewMutableList(_ code: inout WasmCode, ctx: WasmModuleContext) {
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "__kk_array_list_of", 2)
    }

    static func emitIterCollectBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        mode: IterCollectMode,
        argumentCount: Int
    ) {
        let it = argumentCount, dst = argumentCount + 1
        let e = argumentCount + 2, i = argumentCount + 3
        let aux = argumentCount + 4, it2 = argumentCount + 5
        let arr = argumentCount + 6, cnt = argumentCount + 7
        let isSet = mode == .toMutableSet || mode == .toHashSet || mode == .toSet
        // Both the outer iterator and secondary iterators used by flatten
        // and zip can execute user code. Stop at the first iterator failure.
        if mode == .chunked {
            // Validate before invoking the receiver's iterator factory.
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64LeS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "size must be greater than 0")
            emitThrow(&code, ctx: ctx,
                      ctorName: "__kk_illegal_argument_exception_new_message")
            code.end()
        }
        if mode == .take || mode == .drop {
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Requested element count ")
            code.localGet(1)
            code.i64Const(14) // Int
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitLiteralString(&code, ctx: ctx, " is less than zero.")
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
            code.end()
        }
        if mode == .take {
            // A zero count must not invoke a user iterator at all.
            code.localGet(1)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitNewMutableList(&code, ctx: ctx)
            code.op(WasmOpcode.return)
            code.end()
        }
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.localSet(it)
        code.i64Const(0)
        emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        code.localSet(arr)
        if isSet {
            let typeID = mode == .toHashSet
                ? stableNominalTypeID("kotlin.collections.HashSet")
                : stableNominalTypeID("kotlin.collections.LinkedHashSet")
            emitListBoxBody(
                &code, ctx: ctx, typeID: typeID,
                // Populate through the mutable storage helper before publishing a read-only Set.
                readOnly: false,
                arrayLocal: arr, countLocal: nil, objectLocal: dst,
                listItables: false
            )
            emitCollectionItableRegistrations(
                &code, ctx: ctx, objectLocal: dst, set: true, entry: false
            )
        } else {
            code.localGet(arr)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_array_list_of", 2)
            code.localSet(dst)
        }
        if mode == .zip {
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.localSet(it2)
        }
        if mode == .unzip {
            emitNewMutableList(&code, ctx: ctx)
            code.localSet(aux)
        }
        if mode == .chunked {
            // windowedIterator returns an empty iterator immediately when its
            // initial probe is false. A nonempty source is checked again by
            // the traversal loop before the first next call.
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.localGet(dst)
            code.op(WasmOpcode.return)
            code.end()
            emitNewMutableList(&code, ctx: ctx)
            code.localSet(it2)
        }
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        if mode == .take {
            code.localGet(i)
            code.localGet(1)
            code.op(WasmOpcode.i64GeS)
            code.brIf(1)
        }
        if mode == .zip {
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.op(WasmOpcode.i64Eqz)
            code.brIf(1)
        }
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.localSet(e)
        switch mode {
        case .take, .toMutableList, .toMutableSet, .toHashSet, .toSet,
             .reversed, .sorted, .sortedDesc, .sortedWith, .sortedBy,
             .sortedByDesc:
            code.localGet(dst)
            code.localGet(e)
            code.call(ctx.emittedHelperIndex(
                for: isSet ? "__kk_mutable_set_add" : "__kk_mutable_list_add",
                argumentCount: 2
            ))
            if isSet {
                // Equality in Set insertion can call user code. Do not probe the source again on failure.
                code.globalGet(ctx.thrownGlobal)
                code.i64Truthy()
                code.openIf()
                code.i64Const(0)
                code.op(WasmOpcode.return)
                code.end()
            }
            code.op(WasmOpcode.drop)
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
            if mode == .take {
                // Stop immediately after the requested last item, before the
                // next hasNext (which may run user code or throw).
                code.localGet(i)
                code.localGet(1)
                code.op(WasmOpcode.i64Eq)
                code.brIf(1)
            }
        case .distinct:
            code.localGet(dst)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_set_add", 2)
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            code.op(WasmOpcode.drop)
        case .drop:
            code.localGet(i)
            code.localGet(1)
            code.op(WasmOpcode.i64GeS)
            code.openIf()
            code.localGet(dst)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.end()
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
        case .flatten:
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.localSet(it2)
            code.openBlock()
            code.openLoop()
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.op(WasmOpcode.i64Eqz)
            code.brIf(1)
            code.localGet(dst)
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.br(0)
            code.end()
            code.end()
        case .filterNotNull:
            code.localGet(e)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Ne)
            code.openIf()
            code.localGet(dst)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.end()
        case .zipWithNext:
            code.localGet(i)
            code.i64Const(0)
            code.op(WasmOpcode.i64GtS)
            code.openIf()
            code.localGet(dst)
            code.localGet(aux)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_new", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.end()
            code.localGet(e)
            code.localSet(aux)
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
        case .withIndex:
            code.localGet(dst)
            code.localGet(i)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_indexed_value_new", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
        case .unzip:
            code.localGet(dst)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_first", 1)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.localGet(aux)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_second", 1)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
        case .chunked:
            code.localGet(it2)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            emitLoadAt(&code, baseLocal: it2, byteOffset: L.listCountOffset)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(dst)
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            emitNewMutableList(&code, ctx: ctx)
            code.localSet(it2)
            code.end()
        case .zip:
            code.localGet(dst)
            code.localGet(e)
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_new", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
        }
        code.br(0)
        code.end()
        code.end()
        switch mode {
        case .reversed, .sortedDesc:
            if mode == .sortedDesc {
                code.localGet(dst)
                code.i64Const(0)
                emitHelperCall(&code, ctx: ctx, "__kk_wasm_stable_sort_with", 2)
                code.op(WasmOpcode.drop)
            }
            emitLoadAt(&code, baseLocal: dst, byteOffset: L.listArrayOffset)
            code.localSet(arr)
            emitLoadAt(&code, baseLocal: dst, byteOffset: L.listCountOffset)
            code.localSet(cnt)
            code.i64Const(0)
            code.localSet(i)
            code.openBlock()
            code.openLoop()
            code.localGet(i)
            code.localGet(cnt)
            code.i64Const(1)
            code.op(WasmOpcode.i64ShrU)
            code.op(WasmOpcode.i64GeU)
            code.brIf(1)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(i)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.localSet(e)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(i)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(cnt)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localGet(i)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
            code.i64Store(offset: 0)
            code.localGet(arr)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(cnt)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localGet(i)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.localGet(e)
            code.i64Store(offset: 0)
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
            code.br(0)
            code.end()
            code.end()
        case .sorted:
            code.localGet(dst)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_stable_sort_with", 2)
            code.op(WasmOpcode.drop)
        case .sortedWith:
            code.localGet(dst)
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_stable_sort_with", 2)
            code.op(WasmOpcode.drop)
        case .sortedBy, .sortedByDesc:
            code.localGet(dst)
            code.localGet(1)
            code.i64Const(mode == .sortedByDesc ? 1 : 0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_stable_sort_by_selector", 3)
            code.op(WasmOpcode.drop)
        case .chunked:
            emitLoadAt(&code, baseLocal: it2, byteOffset: L.listCountOffset)
            code.i64Const(0)
            code.op(WasmOpcode.i64GtS)
            code.openIf()
            code.localGet(dst)
            code.localGet(it2)
            emitHelperCall(&code, ctx: ctx, "__kk_mutable_list_add", 2)
            code.op(WasmOpcode.drop)
            code.end()
        case .unzip:
            code.localGet(dst)
            code.localGet(aux)
            emitHelperCall(&code, ctx: ctx, "__kk_pair_new", 2)
            code.op(WasmOpcode.return)
        default:
            break
        }
        if mode == .toSet {
            // Preserve the epoch accumulated by successful insertions while sealing the result.
            emitLoadAt(&code, baseLocal: dst, byteOffset: L.listFlagsOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64Or)
            code.localSet(i)
            emitStoreAt(&code, baseLocal: dst, byteOffset: L.listFlagsOffset, valueLocal: i)
        }
        code.localGet(dst)
    }

    /// Signed arrays have a raw count and payload words, not an Iterable itable.
    static func emitSignedArrayNullableEndpointBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, argumentCount: Int,
        wide: Bool, last: Bool, single: Bool
    ) {
        let count = argumentCount
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localTee(count)
        if single {
            code.i64Const(1)
            code.op(WasmOpcode.i64Ne)
        } else {
            code.op(WasmOpcode.i64Eqz)
        }
        code.openIf()
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.return)
        code.end()
        if last {
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(count)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
        } else {
            emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        }
        if wide {
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_long_sentinel", 1)
        } else {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        }
    }

    enum IterScalarMode {
        case count, sumInt, sumFp, sumFloat
        case min, max, minOrNull, maxOrNull
        case first, firstOrNull, last, lastOrNull
        case single, singleOrNull, elementAt, elementAtOrNull
    }

    static func emitIterScalarBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        mode: IterScalarMode,
        argumentCount: Int
    ) {
        let it = argumentCount, e = argumentCount + 1
        let acc = argumentCount + 2, i = argumentCount + 3
        // Collection iteration and Comparable dispatch can execute user
        // code. Preserve the first exception and do not interpret a failed
        // hasNext/next call as an empty collection or an ordinary value.
        func emitEmptyCollection(orNull: Bool) {
            if orNull {
                code.i64Const(L.nullSentinel)
            } else {
                emitLiteralString(&code, ctx: ctx, "Collection is empty.")
                emitThrow(&code, ctx: ctx,
                          ctorName: "__kk_no_such_element_exception_new_message")
            }
            code.op(WasmOpcode.return)
        }
        func emitFirstElement(orNull: Bool) {
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitEmptyCollection(orNull: orNull)
            code.end()
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
            emitReturnIfThrown(&code, ctx: ctx)
        }
        func emitMissingElement() {
            if mode == .elementAtOrNull {
                code.i64Const(L.nullSentinel)
                code.op(WasmOpcode.return)
            } else {
                emitLiteralString(&code, ctx: ctx, "Collection doesn't contain element at index ")
                code.localGet(1)
                code.i64Const(14) // Int
                emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
                emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
                emitLiteralString(&code, ctx: ctx, ".")
                emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
                emitThrow(&code, ctx: ctx, ctorName: "__kk_index_out_of_bounds_exception_new_message")
            }
        }
        if mode == .elementAt || mode == .elementAtOrNull {
            // Negative indices resolve without touching the user's iterator.
            code.localGet(1)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitMissingElement()
            code.end()
        }
        code.localGet(0)
        emitHelperCall(&code, ctx: ctx, "kk_iterable_iterator", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.localSet(it)
        if mode == .first || mode == .firstOrNull {
            emitFirstElement(orNull: mode == .firstOrNull)
            return
        }
        if mode == .min || mode == .max || mode == .minOrNull || mode == .maxOrNull {
            emitFirstElement(orNull: mode == .minOrNull || mode == .maxOrNull)
            code.localSet(acc)
            code.openBlock()
            code.openLoop()
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.op(WasmOpcode.i64Eqz)
            code.brIf(1)
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.localSet(e)
            code.localGet(e)
            code.localGet(acc)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
            emitReturnIfThrown(&code, ctx: ctx)
            code.i64Const(0)
            code.op(mode == .min || mode == .minOrNull
                    ? WasmOpcode.i64LtS : WasmOpcode.i64GtS)
            code.openIf()
            code.localGet(e)
            code.localSet(acc)
            code.end()
            code.br(0)
            code.end()
            code.end()
            code.localGet(acc)
            return
        }
        if mode == .single || mode == .singleOrNull {
            emitFirstElement(orNull: mode == .singleOrNull)
            code.localSet(e)
            code.localGet(it)
            emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
            emitReturnIfThrown(&code, ctx: ctx)
            code.i64Truthy()
            code.openIf()
            if mode == .singleOrNull {
                code.i64Const(L.nullSentinel)
            } else {
                emitLiteralString(
                    &code, ctx: ctx, "Collection has more than one element."
                )
                emitThrow(&code, ctx: ctx,
                          ctorName: "__kk_illegal_argument_exception_new_message")
            }
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(e)
            return
        }
        code.i64Const(0)
        code.localSet(acc)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_hasNext", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.op(WasmOpcode.i64Eqz)
        code.brIf(1)
        code.localGet(it)
        emitHelperCall(&code, ctx: ctx, "kk_iterator_next", 1)
        emitReturnIfThrown(&code, ctx: ctx)
        code.localSet(e)
        switch mode {
        case .count:
            code.localGet(acc)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(acc)
        case .sumInt:
            code.localGet(acc)
            code.localGet(e)
            code.op(WasmOpcode.i64Add)
            code.localSet(acc)
        case .sumFloat:
            // Iterable's erased iterator uses the existing Float unbox ABI.
            // Keep each addition in f32, as in the source accumulation loop.
            code.localGet(acc)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.localGet(e)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_unbox_float", 1)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f32Add)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
            code.localSet(acc)
        case .sumFp:
            emitLoadAt(&code, baseLocal: e, byteOffset: 16)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.localGet(acc)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f64Add)
            code.op(WasmOpcode.i64ReinterpretF64)
            code.localSet(acc)
        case .last, .lastOrNull:
            code.localGet(e)
            code.localSet(acc)
            code.i64Const(1)
            code.localSet(i)
        case .elementAt, .elementAtOrNull:
            code.localGet(i)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(e)
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(i)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(i)
        default:
            break
        }
        code.br(0)
        code.end()
        code.end()
        switch mode {
        case .last, .lastOrNull:
            code.localGet(i)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitEmptyCollection(orNull: mode == .lastOrNull)
            code.end()
            code.localGet(acc)
        case .elementAt, .elementAtOrNull:
            emitMissingElement()
        default:
            code.localGet(acc)
        }
    }

    /// Signed primitive arrays have raw words and a count, not an Iterable itable.
    static func emitSignedArrayExtremumOrNullBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, maximum: Bool,
        wide: Bool, argumentCount: Int
    ) {
        let count = argumentCount, index = argumentCount + 1
        let best = argumentCount + 2, value = argumentCount + 3
        emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
        code.localTee(count)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(L.nullSentinel)
        code.op(WasmOpcode.return)
        code.end()
        emitLoadAt(&code, baseLocal: 0, byteOffset: 0)
        if !wide {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        }
        code.localSet(best)
        code.i64Const(1)
        code.localSet(index)
        code.openBlock()
        code.openLoop()
        code.localGet(index)
        code.localGet(count)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(index)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        if !wide {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        }
        code.localTee(value)
        code.localGet(best)
        code.op(maximum ? WasmOpcode.i64GtS : WasmOpcode.i64LtS)
        code.openIf()
        code.localGet(value)
        code.localSet(best)
        code.end()
        code.localGet(index)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(index)
        code.br(0)
        code.end()
        code.end()
        code.localGet(best)
        if wide {
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_long_sentinel", 1)
        }
    }

    enum PrimArrayMode {
        case sumInt, sumFp, sumFloat, sortedCopy, sortedCopyDesc
    }

    static func emitPrimArrayScanBody(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        unsignedElementMask: Int64? = nil,
        mode: PrimArrayMode,
        argumentCount: Int,
        narrowIntResult: Bool = false
    ) {
        let n = argumentCount, i = argumentCount + 1
        let acc = argumentCount + 2, dst = argumentCount + 3
        let obj = argumentCount + 4
        emitLoadMetaBody(&code)
        code.localSet(n)
        if mode == .sortedCopy || mode == .sortedCopyDesc {
            code.localGet(n)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.localSet(dst)
            code.copyElements(to: dst, from: 0, count: n, index: i)
            code.localGet(dst)
            code.i64Const(mode == .sortedCopyDesc ? 1 : 0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_prim_array_sort", 2)
            code.op(WasmOpcode.drop)
            emitListBoxBody(
                &code, ctx: ctx,
                typeID: L.listTypeID, readOnly: true,
                arrayLocal: dst, countLocal: n, objectLocal: obj
            )
            code.localGet(obj)
            return
        }
        code.i64Const(0)
        code.localSet(acc)
        code.i64Const(0)
        code.localSet(i)
        code.openBlock()
        code.openLoop()
        code.localGet(i)
        code.localGet(n)
        code.op(WasmOpcode.i64GeS)
        code.brIf(1)
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.localGet(i)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(8)
        code.op(WasmOpcode.i32Mul)
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        if let unsignedElementMask {
            code.i64Const(unsignedElementMask)
            code.op(WasmOpcode.i64And)
        }
        if mode == .sumFp {
            code.op(WasmOpcode.f64ReinterpretI64)
            code.localGet(acc)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f64Add)
            code.op(WasmOpcode.i64ReinterpretF64)
        } else if mode == .sumFloat {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.localGet(acc)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f32Add)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        } else {
            code.localGet(acc)
            code.op(WasmOpcode.i64Add)
        }
        code.localSet(acc)
        code.localGet(i)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.localSet(i)
        code.br(0)
        code.end()
        code.end()
        code.localGet(acc)
        if narrowIntResult {
            // Wrapping each addition modulo 2^32 is equivalent to narrowing
            // the final sum; expose a signed Int word to subsequent KIR uses.
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        }
    }
}
