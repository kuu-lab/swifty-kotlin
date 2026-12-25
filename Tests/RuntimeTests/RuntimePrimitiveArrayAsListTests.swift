@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimePrimitiveArrayAsListTests {
    @Test func typedViewsReadAndWriteThroughBackingArray() throws {
        let cases: [(bridge: (Int) -> Int, box: (Int) -> Int, unbox: (Int) -> Int,
                     initial: Int, replacement: Int, rendered: String)] = [
            (kk_booleanArray_asList, kk_box_bool, kk_unbox_bool_static, 1, 0, "true"),
            (kk_charArray_asList, kk_box_char, kk_unbox_char_static, 97, 98, "a"),
            (kk_floatArray_asList, kk_box_float, kk_unbox_float_static,
             Int(Float(1.5).bitPattern), Int(Float(-0.0).bitPattern), "1.5"),
            (kk_doubleArray_asList, kk_box_double_nonnull, kk_unbox_double_nonnull_static,
             Int(bitPattern: UInt(Double(1.5).bitPattern)),
             Int(bitPattern: UInt(Double(-0.0).bitPattern)), "1.5"),
            // KUU-4016: the integer views previously leaked raw words into
            // generic consumers (sorted()/Comparable, `is`, toString).
            (kk_intArray_asList, kk_box_int, kk_unbox_int, 41, -7, "41"),
            (kk_byteArray_asList, kk_box_byte, kk_unbox_int, 41, -7, "41"),
            (kk_shortArray_asList, kk_box_short, kk_unbox_int, 41, -7, "41"),
        ]
        for entry in cases {
            let array = RuntimeArrayBox(length: 2)
            array.elements = [entry.initial, entry.initial]
            let listRaw = entry.bridge(registerRuntimeObject(array))
            let list = try #require(runtimeListBox(from: listRaw))
            #expect(runtimeRenderAnyForPrint(listRaw) == "[\(entry.rendered), \(entry.rendered)]")
            #expect(entry.unbox(list[0]) == entry.initial)
            #expect(entry.unbox(list.values[0].legacyRawValue) == entry.initial)
            #expect(list.childRefs.isEmpty)

            let subList = RuntimeListBox(subListOf: list, fromIndex: 1, toIndex: 2)
            let reversed = RuntimeListBox(reversedViewOf: list)
            let iterator = kk_list_iterator(listRaw)
            array[0] = entry.replacement
            #expect(entry.unbox(kk_list_iterator_next(iterator, nil)) == entry.replacement)
            #expect(entry.unbox(reversed[1]) == entry.replacement)

            subList[0] = entry.box(entry.replacement)
            #expect(array.elements == [entry.replacement, entry.replacement])
            reversed.setValue(runtimeValueFromCollectionABI(entry.box(entry.initial)), at: 0)
            #expect(array[1] == entry.initial)
            list.values = [RuntimeValue(raw: entry.box(entry.initial)),
                           RuntimeValue(raw: entry.box(entry.replacement))]
            #expect(array.elements == [entry.initial, entry.replacement])
            #expect(entry.unbox(list[1]) == entry.replacement)

            let empty = try #require(runtimeListBox(from: entry.bridge(kk_array_new(0))))
            #expect(empty.values.isEmpty)
        }
    }

    /// KUU-4016: `IntArray.asList()` must hand boxed `Int` elements to generic
    /// consumers. `sorted()`/`sortedDescending()`/`List.sort()` reach them
    /// through a `Comparable` checkcast plus the erased `compareTo` dispatch,
    /// both of which a raw machine word cannot satisfy.
    @Test func integerViewsBoxElementsForComparableDispatch() throws {
        let comparableToken = nominalTypeToken(for: "kotlin.Comparable")
        let intToken = nominalTypeToken(for: "kotlin.Int")
        let array = RuntimeArrayBox(length: 2)
        array.elements = [3, 1]
        let listRaw = kk_intArray_asList(registerRuntimeObject(array))
        let list = try #require(runtimeListBox(from: listRaw))

        #expect(kk_op_is(list[0], comparableToken) == 1)
        #expect(kk_op_is(list[0], intToken) == 1)
        var thrown = 0
        #expect(__kk_comparable_compareTo(list[0], list[1], &thrown) > 0)
        #expect(__kk_comparable_compareTo(list[1], list[0], &thrown) < 0)
        #expect(thrown == 0)
    }

    /// The unsigned views sit on signed backing arrays whose storage is
    /// sign-extended: reads must box the logical unsigned payload while
    /// writes normalize back to the signed storage form.
    @Test func unsignedViewsBoxLogicalValuesOverSignedBackingStorage() throws {
        let ubytes = RuntimeArrayBox(length: 2)
        ubytes.elements = [-56, 1] // 200u, 1u
        let ubyteRaw = kk_uByteArray_asList(registerRuntimeObject(ubytes))
        let ubyteView = try #require(runtimeListBox(from: ubyteRaw))
        #expect(runtimeRenderAnyForPrint(ubyteRaw) == "[200, 1]")
        #expect(kk_unbox_int(ubyteView[0]) == 200)
        ubyteView[1] = kk_box_ubyte(201)
        #expect(ubytes.elements == [-56, -55])

        let ushorts = RuntimeArrayBox(length: 1)
        ushorts.elements = [-13031] // 52505u
        let ushortRaw = kk_uShortArray_asList(registerRuntimeObject(ushorts))
        let ushortView = try #require(runtimeListBox(from: ushortRaw))
        #expect(runtimeRenderAnyForPrint(ushortRaw) == "[52505]")
        #expect(kk_unbox_int(ushortView[0]) == 52505)
        ushortView[0] = kk_box_ushort(52506)
        #expect(ushorts.elements == [-13030])

        let uints = RuntimeArrayBox(length: 1)
        uints.elements = [-1] // 4294967295u
        let uintRaw = kk_uIntArray_asList(registerRuntimeObject(uints))
        let uintView = try #require(runtimeListBox(from: uintRaw))
        #expect(runtimeRenderAnyForPrint(uintRaw) == "[4294967295]")
        #expect(kk_unbox_int(uintView[0]) == 4294967295)
        uintView[0] = kk_box_uint(4294967294)
        #expect(uints.elements == [-2])

        let ulongs = RuntimeArrayBox(length: 1)
        ulongs.elements = [-1] // 18446744073709551615uL
        let ulongRaw = kk_uLongArray_asList(registerRuntimeObject(ulongs))
        let ulongView = try #require(runtimeListBox(from: ulongRaw))
        #expect(runtimeRenderAnyForPrint(ulongRaw) == "[18446744073709551615]")
        #expect(kk_unbox_ulong(ulongView[0]) == -1)
        ulongView[0] = kk_box_ulong_nonnull(-2)
        #expect(ulongs.elements == [-2])
    }

    @Test func rawArrayViewFactoriesShareBackingLengthAndUpdates() throws {
        let primitives: [(view: (Int) -> Int, unbox: (Int) -> Int)] = [
            (kk_intArray_asList, kk_unbox_int),
            (kk_longArray_asList, kk_unbox_long),
            (kk_shortArray_asList, kk_unbox_int),
            (kk_byteArray_asList, kk_unbox_int),
            (kk_charArray_asList, kk_unbox_char_static),
            (kk_booleanArray_asList, kk_unbox_bool_static),
            (kk_uLongArray_asList, kk_unbox_ulong),
        ]
        for entry in primitives {
            let array = RuntimeArrayBox(length: 2)
            array.elements = [0, 0]
            let view = try #require(runtimeListBox(from: entry.view(registerRuntimeObject(array))))
            #expect(view.count == 2)
            #expect(entry.unbox(view[0]) == 0)
            array[0] = 1
            #expect(entry.unbox(view[0]) == 1)
            let empty = try #require(runtimeListBox(from: entry.view(kk_array_new(0))))
            #expect(empty.count == 0)
        }
    }

    @Test func genericArrayViewPreservesReferences() throws {
        let string = registerRuntimeObject(RuntimeStringBox("value"))
        let other = registerRuntimeObject(RuntimeStringBox("other"))
        let array = RuntimeArrayBox(length: 2)
        array.elements = [string, other]
        let listRaw = kk_array_asList(registerRuntimeObject(array))
        let list = try #require(runtimeListBox(from: listRaw))
        #expect(list[0] == string)
        #expect(list.childRefs == [string, other])
        // View storage retains the base box, so childRefs reports the base
        // pointer first (keeping it alive for GC/freeze) and then the base's
        // element refs in forward order.
        #expect(RuntimeListBox(reversedViewOf: list).childRefs == [listRaw, string, other])
        #expect(RuntimeListBox(subListOf: list, fromIndex: 0, toIndex: 1).childRefs == [listRaw, string, other])
    }
    @Test func objectArrayViewSupportsReplacementButNotResizing() throws {
        func rawString(_ value: String) -> Int { registerRuntimeObject(RuntimeStringBox(value)) }
        func rawList(_ values: [Int]) -> Int { registerRuntimeObject(RuntimeListBox(elements: values)) }
        func rejects(_ operation: (UnsafeMutablePointer<Int>) -> Int) {
            var thrown = 0
            _ = operation(&thrown)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.UnsupportedOperationException")
        }
        func noChange(_ operation: (UnsafeMutablePointer<Int>) -> Int) {
            var thrown = 0
            #expect(kk_unbox_bool(operation(&thrown)) == 0)
            #expect(thrown == 0)
        }
        let a = rawString("a"), b = rawString("b"), x = rawString("x"), y = rawString("y")
        let z = rawString("z")
        let array = RuntimeArrayBox(length: 2)
        array.elements = [a, b]
        let raw = kk_array_asList(registerRuntimeObject(array))
        let list = try #require(runtimeListBox(from: raw))
        let mutableToken = nominalTypeToken(for: "kotlin.collections.MutableList")
        #expect(kk_op_is(raw, mutableToken) == 1)
        #expect(kk_op_is(raw, nominalTypeToken(for: "kotlin.collections.RandomAccess")) == 1)
        #expect(kk_op_is(kk_intArray_asList(kk_array_new(0)), mutableToken) == 0)
        var thrown = 0
        #expect(kk_mutable_list_set(raw, 0, x, &thrown) == a)
        #expect(thrown == 0)
        #expect(array.elements == [x, b])
        array[1] = y
        #expect(list[1] == y)
        let empty = rawList([]), present = rawList([x]), absent = rawList([z]), all = rawList([x, y])
        rejects { kk_mutable_list_add(raw, z, $0) }
        rejects { kk_mutable_collection_add_throwing(raw, z, $0) }
        noChange { kk_mutable_list_addAll_checked(raw, empty, $0) }
        rejects { kk_mutable_list_addAll_checked(raw, present, $0) }
        rejects { kk_mutable_list_add_at(raw, 0, z, $0) }
        rejects { kk_mutable_list_add_at(raw, 9, z, $0) }
        _ = kk_mutable_list_addAll_at(raw, 9, empty, &thrown)
        #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IndexOutOfBoundsException")
        noChange { kk_mutable_list_remove_checked(raw, z, $0) }
        rejects { kk_mutable_list_remove_checked(raw, x, $0) }
        noChange { kk_mutable_list_removeAll_checked(raw, absent, $0) }
        rejects { kk_mutable_list_removeAll_checked(raw, present, $0) }
        noChange { kk_mutable_list_retainAll_checked(raw, all, $0) }
        rejects { kk_mutable_list_retainAll_checked(raw, present, $0) }
        rejects { kk_mutable_list_removeAt(raw, 0, $0) }
        rejects { kk_mutable_list_removeAt(raw, 9, $0) }
        rejects { kk_mutable_list_clear_checked(raw, $0) }
        rejects { kk_mutable_list_removeFirst(raw, $0) }
        rejects { kk_mutable_list_removeLast(raw, $0) }
        let iterator = kk_mutable_list_listIterator(raw)
        rejects { runtimeListIteratorRemove(iterator, $0) }
        #expect(kk_list_iterator_next(iterator, &thrown) == x)
        #expect(thrown == 0)
        rejects { runtimeListIteratorRemove(iterator, $0) }
        _ = runtimeListIteratorSet(iterator, a, &thrown)
        #expect(thrown == 0)
        #expect(array.elements == [a, y])
        rejects { runtimeListIteratorAdd(iterator, z, $0) }
        let sub = kk_list_subList(raw, 0, 1, &thrown)
        #expect(thrown == 0)
        rejects { kk_mutable_list_add(sub, z, $0) }
        _ = kk_mutable_list_set(sub, 0, x, &thrown)
        #expect(thrown == 0)
        let reversed = kk_mutable_list_as_reversed(raw)
        rejects { kk_mutable_list_add(reversed, z, $0) }
        for view in [sub, reversed] {
            _ = kk_mutable_list_removeAt(view, 9, &thrown)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IndexOutOfBoundsException")
            _ = kk_mutable_list_add_at(view, 9, z, &thrown)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IndexOutOfBoundsException")
            let viewIterator = kk_mutable_list_listIterator(view)
            _ = runtimeListIteratorRemove(viewIterator, &thrown)
            #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalStateException")
            rejects { runtimeListIteratorAdd(viewIterator, z, $0) }
            rejects { kk_mutable_list_clear_checked(view, $0) }
        }
        _ = kk_mutable_list_set(reversed, 0, b, &thrown)
        #expect(thrown == 0)
        #expect(array.elements == [x, b])
        // Legacy callers without a thrown slot must never corrupt the backing array.
        _ = kk_mutable_list_clear(raw)
        #expect(kk_mutable_list_removeFirstOrNull(raw) == runtimeNullSentinelInt)
        #expect(kk_mutable_list_removeLastOrNull(raw) == runtimeNullSentinelInt)
        #expect(array.elements == [x, b])
        #expect(list.count == 2)
        let emptyArray = kk_array_asList(kk_array_new(0))
        _ = kk_mutable_list_clear_checked(emptyArray, &thrown)
        #expect(thrown == 0)
        rejects { kk_mutable_list_add(emptyArray, z, $0) }
        noChange { kk_mutable_list_remove_checked(emptyArray, z, $0) }
    }
}
