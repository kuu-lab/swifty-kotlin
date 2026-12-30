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

    @Test func directListChildRefsPreserveRawTagsAndForwardViewOrder() {
        let first = registerRuntimeObject(RuntimeStringBox("first"))
        let second = registerRuntimeObject(RuntimeStringBox("second"))
        [UInt8(97)].withUnsafeBufferPointer { bytes in
            let list = RuntimeListBox(values: [
                RuntimeValue(raw: first), RuntimeValue(raw: 0), RuntimeValue(charScalar: 65),
                RuntimeValue(stringData: Int(bitPattern: bytes.baseAddress!), length: 1, byteCount: 1, hash: 0),
                RuntimeValue(raw: runtimeNullSentinelInt), RuntimeValue(raw: first), RuntimeValue(raw: second),
            ])
            let listRaw = Int(bitPattern: Unmanaged.passUnretained(list).toOpaque())
            let expected = [first, runtimeNullSentinelInt, first, second]
            #expect(list.childRefs == expected)
            #expect(runtimeStorage.withGCLock { list.gcChildRefsLocked(state: $0) } == expected)
            #expect(RuntimeListBox(reversedViewOf: list).childRefs == [listRaw] + expected)
            #expect(RuntimeListBox(subListOf: list, fromIndex: 1, toIndex: 2).childRefs == [listRaw] + expected)
        }
        #expect(RuntimeListBox(values: []).childRefs.isEmpty)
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

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeSignedArrayAsListTests {
    @Test(arguments: ["Boolean", "Char", "Float", "Double", "Long", "Int", "Byte", "Short"])
    func typedLiveViewPreservesPrimitiveValues(kind: String) throws {
        let words: [Int]
        let expected: String
        let reversedExpected: String
        let second: String
        let makeView: (Int) -> Int
        switch kind {
        case "Boolean":
            words = [1, 0]
            expected = "[true, false]"
            reversedExpected = "[false, true]"
            second = "false"
            makeView = kk_booleanArray_asList
        case "Int", "Byte", "Short":
            // KUU-4016: the integer views must box their elements the same way
            // the floating/boolean/char views already did; a raw word leaks
            // into Comparable/`is`/toString generic consumers otherwise.
            words = [3, 1]
            expected = "[3, 1]"
            reversedExpected = "[1, 3]"
            second = "1"
            switch kind {
            case "Int": makeView = kk_intArray_asList
            case "Byte": makeView = kk_byteArray_asList
            default: makeView = kk_shortArray_asList
            }
        case "Char":
            words = [99, 97]
            expected = "[c, a]"
            reversedExpected = "[a, c]"
            second = "a"
            makeView = kk_charArray_asList
        case "Float":
            words = [Int(Float(1.5).bitPattern), Int(Float(-0.0).bitPattern)]
            expected = "[1.5, -0.0]"
            reversedExpected = "[-0.0, 1.5]"
            second = "-0.0"
            makeView = kk_floatArray_asList
        case "Double":
            words = [Int(bitPattern: UInt(Double(1.5).bitPattern)), Int.min]
            expected = "[1.5, -0.0]"
            reversedExpected = "[-0.0, 1.5]"
            second = "-0.0"
            makeView = kk_doubleArray_asList
        default:
            words = [Int.min, 7]
            expected = "[-9223372036854775808, 7]"
            reversedExpected = "[7, -9223372036854775808]"
            second = "7"
            makeView = kk_longArray_asList
        }
        let array = RuntimeArrayBox(length: words.count)
        array.elements = words
        let raw = makeView(registerRuntimeObject(array))
        let view = try #require(runtimeListBox(from: raw))
        #expect(runtimeElementToString(raw) == expected)

        // Writes keep primitive storage raw; reads and iterators stay typed.
        view[1] = view[0]
        #expect(array.elements == [words[0], words[0]])
        array.elements[0] = words[1]
        #expect(runtimeElementToString(raw) == reversedExpected)
        let iterator = kk_list_iterator(raw)
        var thrown = 0
        let element = kk_list_iterator_next(iterator, &thrown)
        #expect(thrown == 0)
        #expect(runtimeElementToString(element) == second)
        view.withMutableValues { $0.reverse() }
        #expect(array.elements == [words[0], words[1]])
        #expect(runtimeElementToString(makeView(kk_array_new(0))) == "[]")
    }
}

import Foundation
@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeUnsignedArrayAsListTests {
    private func makeRuntimeArray(_ elements: [Int]) -> Int {
        let box = RuntimeArrayBox(length: elements.count)
        box.elements = elements
        return registerRuntimeObject(box)
    }

    private func arrayElements(from raw: Int) -> [Int] {
        runtimeArrayBox(from: raw)?.elements ?? []
    }

    // List elements are boxed generic values; `.elements` exposes their raw ABI
    // handles, so tests unbox them to compare logical primitive values.
    private func listElements(from raw: Int, unbox: (Int) -> Int) -> [Int] {
        (runtimeListBox(from: raw)?.elements ?? []).map(unbox)
    }

    @Test func unsignedAsListPreservesElementKindAndRegistration() throws {
        let rows: [(makeView: (Int) -> Int, maxText: String, minRaw: Int)] = [
            (kk_uByteArray_asList, "255", -128),
            (kk_uShortArray_asList, "65535", -32768),
            (kk_uIntArray_asList, "4294967295", Int(Int32.min)),
            (kk_uLongArray_asList, "18446744073709551615", Int.min),
        ]
        for row in rows {
            let arrayRaw = makeRuntimeArray([-1, row.minRaw])
            let array = try #require(runtimeArrayBox(from: arrayRaw))
            let raw = row.makeView(arrayRaw)
            let view = try #require(runtimeListBox(from: raw))
            #expect(view.isEffectivelyFixedSize)
            // Typed views do not receive the object-array view's explicit
            // mutable/random-access registration.
            #expect(runtimeObjectTypeID(rawValue: raw) == listRuntimeTypeID)
            #expect(runtimeElementToString(view[0]) == row.maxText)
            let iterator = kk_list_iterator(raw)
            #expect(runtimeElementToString(kk_list_iterator_next(iterator, nil)) == row.maxText)
            view[1] = view[0]
            #expect(array.elements == [-1, -1])
            array.elements[0] = 0
            #expect(runtimeElementToString(raw) == "[0, \(row.maxText)]")
            #expect(runtimeElementToString(row.makeView(makeRuntimeArray([]))) == "[]")
        }

        let objectView = kk_array_asList(makeRuntimeArray([]))
        #expect(runtimeObjectTypeID(rawValue: objectView) == runtimeListViewTypeID(mutable: true, randomAccess: true))
        let signedView = kk_intArray_asList(makeRuntimeArray([]))
        #expect(runtimeObjectTypeID(rawValue: signedView) == listRuntimeTypeID)
    }

    @Test func unsignedPrimitiveArraySignedViewsShareBackingStorage() {
        let ubyteRaw = makeRuntimeArray([1, 2])
        let byteRaw = kk_uByteArray_asByteArray(ubyteRaw)
        #expect(byteRaw != ubyteRaw)
        runtimeArrayBox(from: byteRaw)?.elements[1] = 127
        #expect(arrayElements(from: ubyteRaw) == [1, 127])

        let ushortRaw = makeRuntimeArray([10, 20])
        let shortRaw = kk_uShortArray_asShortArray(ushortRaw)
        #expect(shortRaw != ushortRaw)
        runtimeArrayBox(from: shortRaw)?.elements[0] = 32_767
        #expect(arrayElements(from: ushortRaw) == [32_767, 20])

        let uintRaw = makeRuntimeArray([100, 200])
        let intRaw = kk_uIntArray_asIntArray(uintRaw)
        #expect(intRaw != uintRaw)
        runtimeArrayBox(from: intRaw)?.elements[1] = 900
        #expect(arrayElements(from: uintRaw) == [100, 900])

        let ulongRaw = makeRuntimeArray([1000, 2000])
        let longRaw = kk_uLongArray_asLongArray(ulongRaw)
        #expect(longRaw != ulongRaw)
        runtimeArrayBox(from: longRaw)?.elements[0] = 9_000
        #expect(arrayElements(from: ulongRaw) == [9_000, 2000])
    }

    @Test func signedPrimitiveArrayUnsignedViewsShareBackingStorage() {
        let byteRaw = makeRuntimeArray([1, 2, 3])
        let ubyteRaw = kk_byteArray_asUByteArray(byteRaw)
        #expect(ubyteRaw != byteRaw)
        runtimeArrayBox(from: byteRaw)?.elements[1] = 9
        #expect(arrayElements(from: ubyteRaw) == [1, 9, 3])

        let shortRaw = makeRuntimeArray([10, 20, 30])
        let ushortRaw = kk_shortArray_asUShortArray(shortRaw)
        #expect(ushortRaw != shortRaw)

        let intRaw = makeRuntimeArray([100, 200])
        let uintRaw = kk_intArray_asUIntArray(intRaw)
        #expect(uintRaw != intRaw)

        let longRaw = makeRuntimeArray([1000, 2000])
        let ulongRaw = kk_longArray_asULongArray(longRaw)
        #expect(ulongRaw != longRaw)
    }

    @Test func uIntArrayToListNormalizesSignedBackingAndCopiesElements() {
        let intRaw = makeRuntimeArray([-1, -2_147_483_648, 0, 2_147_483_647])
        let uintRaw = kk_intArray_asUIntArray(intRaw)
        let listRaw = kk_uIntArray_toList(uintRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [4_294_967_295, 2_147_483_648, 0, 2_147_483_647])
        #expect(arrayElements(from: intRaw) == [-1, -2_147_483_648, 0, 2_147_483_647])
        runtimeArrayBox(from: intRaw)?.elements[0] = 1
        #expect(listElements(from: listRaw, unbox: kk_unbox_int).first == 4_294_967_295)
        #expect(listElements(from: kk_uIntArray_toList(makeRuntimeArray([])), unbox: kk_unbox_int).isEmpty)
    }

    @Test func uByteArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([1, 2, 3])
        let listRaw = kk_uByteArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [1, 2, 3])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 9

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [1, 9, 3])
    }

    @Test func uShortArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([10, 20, 30])
        let listRaw = kk_uShortArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [10, 20, 30])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 90

        #expect(listElements(from: listRaw, unbox: kk_unbox_int) == [10, 90, 30])
    }

    @Test func uLongArrayAsListViewReflectsMutations() throws {
        let arrayRaw = makeRuntimeArray([1000, 2000, 3000])
        let listRaw = kk_uLongArray_asList(arrayRaw)

        #expect(listElements(from: listRaw, unbox: kk_unbox_ulong) == [1000, 2000, 3000])

        let arrayBox = try #require(runtimeArrayBox(from: arrayRaw), "Expected a runtime array box.")
        arrayBox.elements[1] = 9000

        #expect(listElements(from: listRaw, unbox: kk_unbox_ulong) == [1000, 9000, 3000])
    }

    @Test func unsignedPrimitiveArrayToTypedArrayCopiesElements() {
        let ubyteRaw = makeRuntimeArray([1, 2, 3])
        let ubyteCopy = __kk_array_copyOf(ubyteRaw)
        #expect(ubyteCopy != ubyteRaw)
        #expect(arrayElements(from: ubyteCopy) == [1, 2, 3])

        let ushortRaw = makeRuntimeArray([10, 20, 30])
        let ushortCopy = __kk_array_copyOf(ushortRaw)
        #expect(ushortCopy != ushortRaw)
        #expect(arrayElements(from: ushortCopy) == [10, 20, 30])

        let uintRaw = makeRuntimeArray([100, 200])
        let uintCopy = __kk_array_copyOf(uintRaw)
        runtimeArrayBox(from: uintCopy)?.elements[1] = 900
        #expect(arrayElements(from: uintRaw) == [100, 200])
        #expect(arrayElements(from: uintCopy) == [100, 900])

        let ulongRaw = makeRuntimeArray([1000, 2000])
        let ulongCopy = __kk_array_copyOf(ulongRaw)
        runtimeArrayBox(from: ulongCopy)?.elements[0] = 9000
        #expect(arrayElements(from: ulongRaw) == [1000, 2000])
        #expect(arrayElements(from: ulongCopy) == [9000, 2000])
    }

}
