import Foundation
@testable import Runtime
import Testing

private let comparatorObjectCompare: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, a, b, _ in
    guard let receiverPtr = UnsafeMutableRawPointer(bitPattern: receiver) else {
        return 0
    }
    guard let box = tryCast(receiverPtr, to: RuntimeObjectBox.self) else {
        return 0
    }
    let mode = box.elements.first ?? 0
    if mode == 0 {
        if a < b { return -1 }
        if a > b { return 1 }
        return 0
    }
    if a < b { return 1 }
    if a > b { return -1 }
    return 0
}

private func makeRuntimeString(_ value: String) -> Int {
    registerRuntimeObject(RuntimeStringBox(value))
}

private func withComparatorObject(mode: Int, body: (Int) -> Void) {
    let object = kk_object_new(1, 0)
    let payload = UnsafeMutableRawPointer(bitPattern: object)!
    guard let box = tryCast(payload, to: RuntimeObjectBox.self) else {
        return
    }
    box.elements[0] = mode
    _ = kk_object_register_itable_method(object, 0, 0, unsafeBitCast(comparatorObjectCompare, to: Int.self))
    // Interface-typed call sites (e.g. `__kk_compare_with_comparator`) resolve
    // the itable slot dynamically via kk_itable_lookup_dynamic, keyed by the
    // kotlin.Comparator stable type ID, so the hand-built object must record
    // the same iface -> slot 0 mapping compiler-emitted classes get from
    // kk_object_register_itable_iface. Without it the lookup returns 0 and the
    // bridge panics with "method not found in vtable/itable".
    _ = kk_object_register_itable_iface(
        object,
        Int(runtimeStableNominalTypeID(fqName: "kotlin.Comparator")),
        0
    )
    body(object)
}

// MARK: - Tests

@Suite(.runtimeIsolation(.all))
struct RuntimeComparatorTests {
    private func __kk_comparable_compareTo(_ lhs: Int, _ rhs: Int) -> Int {
        Runtime.__kk_comparable_compareTo(lhs, rhs, nil)
    }

    // MARK: - compareBy ascending

    // MARK: - compareByDescending

    // MARK: - compareValues

    // KSP-461: `compareValues` is bundled Kotlin source; the residual runtime
    // entry point is the generic comparison core reached through `compareTo` on a
    // `Comparable<*>` receiver.
    @Test
    func testComparableCompareToOrdersBoxedValues() {
        #expect(__kk_comparable_compareTo(kk_box_int(3), kk_box_int(7)) < 0)
        #expect(__kk_comparable_compareTo(kk_box_int(5), kk_box_int(5)) == 0)
        #expect(__kk_comparable_compareTo(kk_box_int(9), kk_box_int(2)) > 0)
    }

    @Test
    func testComparableCompareToPreservesNarrowBoxDifference() {
        #expect(__kk_comparable_compareTo(kk_box_byte(-128), kk_box_byte(127)) == -255)
        #expect(__kk_comparable_compareTo(kk_box_short(32767), kk_box_short(-32768)) == 65535)
        #expect(__kk_comparable_compareTo(kk_box_byte(3), kk_box_byte(3)) == 0)
        #expect(__kk_comparable_compareTo(kk_box_int(-128), kk_box_int(127)) == -1)
    }

    @Test
    func testComparableCharCompareToPreservesCodeUnitDifference() {
        let values = [0, 97, 122, 0x7FFF, 0x8000, 0xD800, 0xDC00, 0xFFFF]
        let boxedValues = values.map { kk_box_char($0) }
        for (lhsIndex, lhs) in values.enumerated() {
            for (rhsIndex, rhs) in values.enumerated() {
                #expect(__kk_comparable_compareTo(boxedValues[lhsIndex], boxedValues[rhsIndex]) == lhs - rhs)
                #expect(__kk_comparable_compareTo(boxedValues[lhsIndex], rhs) == lhs - rhs)
            }
        }
        #expect(__kk_comparable_compareTo(kk_box_int(122), kk_box_int(97)) == 1)
        #expect(__kk_comparable_compareTo(kk_box_int(97), kk_box_int(122)) == -1)
        #expect(__kk_comparable_compareTo(kk_box_char(122), runtimeNullSentinelInt) == 1)
        #expect(__kk_comparable_compareTo(runtimeNullSentinelInt, kk_box_char(122)) == -1)
    }

    @Test
    func testComparableCompareToOrdersNullsFirst() {
        #expect(__kk_comparable_compareTo(runtimeNullSentinelInt, kk_box_int(1)) < 0)
        #expect(__kk_comparable_compareTo(kk_box_int(1), runtimeNullSentinelInt) > 0)
        #expect(__kk_comparable_compareTo(runtimeNullSentinelInt, runtimeNullSentinelInt) == 0)
    }

    // Regression (KSP-659): a boxed zero can reach the comparison core as the raw
    // value 0 (e.g. the generic element argument of `Array<Int>.binarySearch(0)`).
    // It must compare as the integer zero and must not be mistaken for `null`.
    @Test
    func testComparableCompareToBoxedZeroIsNotNull() {
        #expect(__kk_comparable_compareTo(kk_box_int(0), 0) == 0)
        #expect(__kk_comparable_compareTo(0, kk_box_int(0)) == 0)
        #expect(__kk_comparable_compareTo(0, 0) == 0)
        #expect(__kk_comparable_compareTo(0, kk_box_int(5)) < 0)
        #expect(__kk_comparable_compareTo(kk_box_int(5), 0) > 0)
    }

    // Regression (KSP-461): `String.compareTo` returns the difference of the first
    // differing characters in Kotlin, and the generic comparison core has to report
    // the same magnitude (it used to normalise the result to -1/0/1).
    @Test
    func testComparableCompareToReportsKotlinStringDifference() {
        #expect(
            __kk_comparable_compareTo(makeRuntimeString("a"), makeRuntimeString("c")) == -2
        )
        #expect(
            __kk_comparable_compareTo(makeRuntimeString("c"), makeRuntimeString("a")) == 2
        )
        #expect(
            __kk_comparable_compareTo(makeRuntimeString("ab"), makeRuntimeString("abcd")) == -2
        )
        #expect(
            __kk_comparable_compareTo(makeRuntimeString("abc"), makeRuntimeString("abc")) == 0
        )
    }

    // KUU-626: Kotlin compares strings by UTF-16 code units. The high
    // surrogate of a supplementary character therefore sorts before a BMP
    // character at U+E000, even though the Unicode scalar value is larger.
    @Test
    func testStringCompareToOrdersSupplementaryCharacterBeforePrivateUseBMP() {
        let supplementary = makeRuntimeString("𐀀")
        let bmp = makeRuntimeString("")

        #expect(__kk_string_compareTo_member(supplementary, bmp) == -2048)
        #expect(__kk_string_compareTo_member(bmp, supplementary) == 2048)
        #expect(__kk_comparable_compareTo(supplementary, bmp) == -2048)
        #expect(__kk_comparable_compareTo(bmp, supplementary) == 2048)
    }

    // Regression (KSP-659): only the null sentinel counts as `null`, so a real
    // null orders strictly below a boxed zero (previously they compared equal).
    @Test
    func testComparableCompareToNullOrdersBelowBoxedZero() {
        #expect(__kk_comparable_compareTo(runtimeNullSentinelInt, 0) < 0)
        #expect(__kk_comparable_compareTo(0, runtimeNullSentinelInt) > 0)
    }

    // KSP-461: explicit comparator arguments (e.g. `maxWith`) route through the
    // demoted invocation bridge, which dispatches the comparator object's compare.
    @Test
    func testCompareWithComparatorDispatchesComparatorObject() {
        withComparatorObject(mode: 0) { comparatorRaw in
            #expect(__kk_compare_with_comparator(comparatorRaw, 3, 7, nil) < 0)
            #expect(__kk_compare_with_comparator(comparatorRaw, 7, 3, nil) > 0)
            #expect(__kk_compare_with_comparator(comparatorRaw, 7, 7, nil) == 0)
        }
        withComparatorObject(mode: 1) { comparatorRaw in
            #expect(__kk_compare_with_comparator(comparatorRaw, 3, 7, nil) > 0)
        }
    }

    // MARK: - thenBy

    // MARK: - thenDescending

    // MARK: - thenComparator

    // MARK: - reversed

    // MARK: - naturalOrder / reverseOrder

    @Test
    func testCaseInsensitiveOrderComparatorObjectDispatchesThroughITable() {
        let comparatorRaw = __kk_string_case_insensitive_order()
        let compareFnPtr = kk_itable_lookup(comparatorRaw, 0, 0)
        #expect(compareFnPtr != 0)

        let compareFn = unsafeBitCast(compareFnPtr, to: RuntimeCollectionLambda2.self)
        #expect(
            compareFn(comparatorRaw, makeRuntimeString("alpha"), makeRuntimeString("ALPHA"), nil) == 0
        )
        #expect(
            compareFn(comparatorRaw, makeRuntimeString("apple"), makeRuntimeString("banana"), nil) < 0
        )
        #expect(
            compareFn(comparatorRaw, makeRuntimeString("Zoo"), makeRuntimeString("apple"), nil) > 0
        )
    }

}

// BUG-161: sorting a list of user-defined `Comparable` implementations used to
// dispatch `compareTo` through a two-argument function pointer, so the callee
// read the thrown-channel pointer from an uninitialized register and crashed
// with SIGSEGV. Compiler-emitted members follow the
// `(receiver, args..., outThrown)` ABI and may return a boxed `Int`, which is
// what the trampolines below emulate.

private let userClassTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Version")
private let comparableTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.Comparable")
private let comparableInterfaceSlot = 1

private func userValue(_ raw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeObjectBox.self)
    else {
        return Int.min
    }
    return box.elements[0]
}

private let userCompareTo: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    let lhs = userValue(receiver)
    let rhs = userValue(other)
    if lhs == rhs { return kk_box_int(0) }
    return kk_box_int(lhs < rhs ? -1 : 1)
}

private func makeUserComparable(_ value: Int) -> Int {
    let object = kk_object_new(1, 0)
    if let payload = UnsafeMutableRawPointer(bitPattern: object),
       let box = tryCast(payload, to: RuntimeObjectBox.self)
    {
        box.elements[0] = value
    }
    runtimeRegisterObjectType(rawValue: object, classID: userClassTypeID)
    runtimeRegisterTypeEdge(childTypeID: userClassTypeID, parentTypeID: comparableTypeID)
    _ = kk_object_register_itable_iface(object, Int(comparableTypeID), comparableInterfaceSlot)
    _ = kk_object_register_itable_method(
        object,
        comparableInterfaceSlot,
        0,
        unsafeBitCast(userCompareTo, to: Int.self)
    )
    return object
}

@Suite(.runtimeIsolation(.all))
struct RuntimeComparableSortedTests {
    @Test
    func compareValuesUnboxesUserCompareToResult() {
        let smaller = makeUserComparable(1)
        let larger = makeUserComparable(2)
        #expect(runtimeCompareValues(smaller, larger) == -1)
        #expect(runtimeCompareValues(larger, smaller) == 1)
        #expect(runtimeCompareValues(larger, makeUserComparable(2)) == 0)
    }
}
