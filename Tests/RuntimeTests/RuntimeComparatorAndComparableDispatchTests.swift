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
    func comparableResolverPreservesSlotFallbackAndThrownChannels() {
        let lhs = kk_object_new(1, 0)
        let rhs = kk_object_new(1, 0)
        runtimeRegisterObjectType(rawValue: lhs, classID: userClassTypeID)
        runtimeRegisterObjectType(rawValue: rhs, classID: userClassTypeID)
        runtimeRegisterTypeEdge(childTypeID: userClassTypeID, parentTypeID: comparableTypeID)
        // Register only the legacy slot zero, no dynamic interface registration.
        let callback: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, outThrown in
            outThrown?.pointee = runtimeAllocateThrowable(message: "compare failure")
            return kk_box_int(7)
        }
        _ = kk_object_register_itable_method(lhs, 0, 0, unsafeBitCast(callback, to: Int.self))
        #expect(kk_itable_lookup_dynamic(lhs, Int(comparableTypeID), 0) == 0)
        #expect(kk_itable_lookup(lhs, 0, 0) != 0)
        var thrown = 0
        #expect(runtimeInvokeComparable(lhs: lhs, rhs: rhs, outThrown: &thrown) == 7)
        #expect(throwableBox(from: thrown)?.message == "compare failure")
        #expect(runtimeInvokeComparable(lhs: lhs, rhs: rhs, outThrown: nil) == 7)
        thrown = 0
        #expect(runtimeCompareComparableValues(lhs: lhs, rhs: rhs, outThrown: &thrown) == 0)
        #expect(throwableBox(from: thrown)?.message == "compare failure")

        let unrelated = kk_object_new(1, 0)
        runtimeRegisterObjectType(rawValue: unrelated, classID: runtimeStableNominalTypeID(fqName: "test.Unrelated"))
        thrown = 0
        #expect(runtimeCompareComparableValues(lhs: lhs, rhs: unrelated, outThrown: &thrown) == nil)
        #expect(thrown == 0)
        #expect(runtimeInvokeComparable(lhs: lhs, rhs: unrelated, outThrown: &thrown) == 7)
        #expect(throwableBox(from: thrown)?.message == "compare failure")
        #expect(runtimeInvokeComparable(lhs: rhs, rhs: lhs, outThrown: nil) == nil)
        #expect(runtimeCompareComparableValues(lhs: rhs, rhs: lhs) == nil)
    }

    @Test
    func primitiveFloatingCompareUsesRegisteredBoxesAndRawBits() {
        let floatKind: Int32 = 6
        let doubleKind: Int32 = 7
        let floatNegativeZero = kk_float_to_bits(-0.0)
        let doubleNegativeZero = kk_double_to_bits(-0.0)
        let boxedFloat = kk_box_float(floatNegativeZero)
        let boxedDouble = kk_box_double_nonnull(doubleNegativeZero)
        #expect(kk_primitive_compareTo(boxedFloat, 0, floatKind) == -1)
        #expect(kk_primitive_compareTo(0, boxedDouble, doubleKind) == 1)
        #expect(kk_primitive_compareTo(boxedFloat, boxedDouble, floatKind) == 0)
        #expect(kk_primitive_compareTo(boxedDouble, doubleNegativeZero, doubleKind) == 0)
        #expect(kk_primitive_compareTo(floatNegativeZero, 0, floatKind) == -1)
        #expect(kk_primitive_compareTo(kk_box_float(kk_float_to_bits(.nan)), 0, floatKind) == 1)
        #expect(kk_primitive_compareTo(kk_double_to_bits(.infinity), boxedDouble, doubleKind) == 1)
        #expect(kk_primitive_compareTo(0, 0, doubleKind) == 0)
    }

    @Test
    func compareValuesUnboxesUserCompareToResult() {
        let smaller = makeUserComparable(1)
        let larger = makeUserComparable(2)
        #expect(runtimeCompareValues(smaller, larger) == -1)
        #expect(runtimeCompareValues(larger, smaller) == 1)
        #expect(runtimeCompareValues(larger, makeUserComparable(2)) == 0)
    }
}

// BUG-170: comparison operators on an erased `T : Comparable<T>` receiver lower
// to `kk_compare_any`, which used to require both operands to have the exact
// same runtime type. Subclass/base pairs and siblings sharing a Comparable
// interface therefore fell through to raw heap-address comparison instead of
// the user `compareTo`. Unrelated Comparable classes must still fall back,
// because their `compareTo` parameter types are incompatible.

private let rankedTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Ranked")
private let bronzeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Bronze")
private let goldTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Gold")
private let animalTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Animal")
private let elephantTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Elephant")
private let moneyTypeID: Int64 = runtimeStableNominalTypeID(fqName: "test.Money")

private nonisolated(unsafe) var compareToInvocations = 0

private func objectValue(_ raw: Int) -> Int {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeObjectBox.self)
    else {
        return Int.min
    }
    return box.elements[0]
}

private let valueCompareTo: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    compareToInvocations += 1
    let lhs = objectValue(receiver)
    let rhs = objectValue(other)
    if lhs == rhs { return kk_box_int(0) }
    return kk_box_int(lhs < rhs ? -1 : 1)
}

private func makeComparable(value: Int, typeID: Int64, supertypes: [Int64]) -> Int {
    let object = kk_object_new(1, 0)
    if let payload = UnsafeMutableRawPointer(bitPattern: object),
       let box = tryCast(payload, to: RuntimeObjectBox.self)
    {
        box.elements[0] = value
    }
    runtimeRegisterObjectType(rawValue: object, classID: typeID)
    for supertype in supertypes {
        runtimeRegisterTypeEdge(childTypeID: typeID, parentTypeID: supertype)
    }
    _ = kk_object_register_itable_iface(object, Int(comparableTypeID), comparableInterfaceSlot)
    _ = kk_object_register_itable_method(
        object,
        comparableInterfaceSlot,
        0,
        unsafeBitCast(valueCompareTo, to: Int.self)
    )
    return object
}

// `Bronze`/`Gold` both implement `Ranked : Comparable<Ranked>`.
private func makeBronze(_ value: Int) -> Int {
    runtimeRegisterTypeEdge(childTypeID: rankedTypeID, parentTypeID: comparableTypeID)
    return makeComparable(value: value, typeID: bronzeTypeID, supertypes: [rankedTypeID])
}

private func makeGold(_ value: Int) -> Int {
    runtimeRegisterTypeEdge(childTypeID: rankedTypeID, parentTypeID: comparableTypeID)
    return makeComparable(value: value, typeID: goldTypeID, supertypes: [rankedTypeID])
}

// `Elephant : Animal`, where `Animal : Comparable<Animal>`.
private func makeAnimal(_ value: Int) -> Int {
    makeComparable(value: value, typeID: animalTypeID, supertypes: [comparableTypeID])
}

private func makeElephant(_ value: Int) -> Int {
    makeComparable(value: value, typeID: elephantTypeID, supertypes: [animalTypeID])
}

// `Money : Comparable<Money>` shares no supertype with `Animal` beyond Comparable.
private func makeMoney(_ value: Int) -> Int {
    makeComparable(value: value, typeID: moneyTypeID, supertypes: [comparableTypeID])
}

@Suite(.runtimeIsolation(.all))
struct RuntimeErasedComparableDispatchTests {
    @Test
    func compareAnyDispatchesCompareToAcrossSubclassAndBase() {
        let animal = makeAnimal(10)
        let elephant = makeElephant(100)
        #expect(kk_compare_any(animal, elephant) == -1)
        #expect(kk_compare_any(elephant, animal) == 1)
        #expect(kk_compare_any(elephant, makeAnimal(100)) == 0)
    }

    @Test
    func compareAnyDispatchesCompareToAcrossSiblingsSharingComparableInterface() {
        let bronze = makeBronze(1)
        let gold = makeGold(3)
        #expect(kk_compare_any(bronze, gold) == -1)
        #expect(kk_compare_any(gold, bronze) == 1)
    }

    @Test(arguments: [false, true], [false, true])
    func sequenceExtremaKeepFirstEqualElementAndCompareOncePerElement(sequence: Bool, maximum: Bool) {
        let middle = makeAnimal(5)
        let firstMin = makeAnimal(1)
        let firstMax = makeAnimal(9)
        let secondMin = makeAnimal(1)
        let secondMax = makeAnimal(9)
        let values = [middle, firstMin, firstMax, secondMin, secondMax]
        let call = maximum ? kk_sequence_maxOrNull : kk_sequence_minOrNull
        func source(_ values: [Int]) -> Int {
            let list = runtimeTestMakeList(values)
            return sequence ? kk_sequence_from_list(list) : list
        }
        compareToInvocations = 0
        #expect(call(source(values)) == (maximum ? firstMax : firstMin))
        #expect(compareToInvocations == 4)
        compareToInvocations = 0
        #expect(call(source([middle])) == middle)
        #expect(call(source([])) == runtimeNullSentinelInt)
        #expect(compareToInvocations == 0)
    }

    @Test
    func compareAnySkipsCompareToForUnrelatedComparableTypes() {
        let animal = makeAnimal(1)
        let money = makeMoney(2)
        compareToInvocations = 0
        _ = kk_compare_any(animal, money)
        #expect(compareToInvocations == 0)
    }
}

#if canImport(Testing)
/// KUU-637: `kk_compare_any` (generic `Comparable` `minOf`/`maxOf`) must follow
/// the `Double.compare` / `Float.compare` total order, where `-0.0` sorts
/// before `0.0`. Collection comparisons already did; the type-erased path
/// used to treat IEEE equality as compare-equal.
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeCompareAnySignedZeroTests {
    private func boxDouble(_ value: Double) -> Int {
        kk_box_double_nonnull(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
    }

    private func boxFloat(_ value: Float) -> Int {
        kk_box_float(Int(value.bitPattern))
    }

    @Test
    func testCompareAnyOrdersBoxedDoubleSignedZeros() {
        let negativeZero = boxDouble(-0.0)
        let positiveZero = boxDouble(0.0)

        #expect(kk_compare_any(negativeZero, positiveZero) == -1)
        #expect(kk_compare_any(positiveZero, negativeZero) == 1)
        #expect(kk_compare_any(positiveZero, boxDouble(0.0)) == 0)
        #expect(kk_compare_any(negativeZero, boxDouble(-0.0)) == 0)
    }

    @Test
    func testCompareAnyOrdersBoxedFloatSignedZeros() {
        let negativeZero = boxFloat(-0.0)
        let positiveZero = boxFloat(0.0)

        #expect(kk_compare_any(negativeZero, positiveZero) == -1)
        #expect(kk_compare_any(positiveZero, negativeZero) == 1)
        #expect(kk_compare_any(positiveZero, boxFloat(0.0)) == 0)
        #expect(kk_compare_any(negativeZero, boxFloat(-0.0)) == 0)
    }
}
#endif
