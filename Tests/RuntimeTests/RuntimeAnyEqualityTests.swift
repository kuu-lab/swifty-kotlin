#if canImport(Testing)
@testable import Runtime
import Testing

private let runtimeAnyEqualityOverride: @convention(c) (
    Int,
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { lhs, rhs, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(lhs, 0, nil) == kk_array_get(rhs, 0, nil) ? 1 : 0
}

private let runtimeAnyHashCodeOverride: @convention(c) (
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil)
}

private let runtimeDeepHashThrowingOverride: @convention(c) (
    Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = kk_array_get(receiver, 0, nil)
    return 0
}

private let runtimeDeepHashCountingOverride: @convention(c) (
    Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    _ = kk_array_set(receiver, 1, kk_array_get(receiver, 1, nil) + 1, nil)
    return kk_array_get(receiver, 0, nil)
}

private let runtimeObjectsNullEqualityOverride: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { _, rhs, outThrown in
    outThrown?.pointee = 0
    return rhs == runtimeNullSentinelInt ? 1 : 0
}

private let runtimeObjectsThrowingEqualityOverride: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { lhs, _, outThrown in
    outThrown?.pointee = kk_array_get(lhs, 0, nil)
    return 0
}

private let runtimeListCountingThrowingEqualityOverride: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { lhs, _, outThrown in
    _ = kk_array_set(lhs, 1, kk_array_get(lhs, 1, nil) + 1, nil)
    outThrown?.pointee = kk_array_get(lhs, 0, nil)
    // The channel, not the callback result, determines failure.
    return 1
}

private let runtimeAnyEntryValueGetter: @convention(c) (
    Int,
    UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 1, nil)
}

private let runtimeAnyEntryHashOverride: @convention(c) (
    Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    return kk_array_get(receiver, 0, nil) ^ kk_array_get(receiver, 1, nil)
}

private let runtimeAnyEntryIdentityHashOverride: @convention(c) (
    Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, outThrown in
    outThrown?.pointee = 0
    return Int(Int32(truncatingIfNeeded: kk_native_identityHashCode(kk_array_get(receiver, 0, nil)))
        ^ Int32(truncatingIfNeeded: kk_native_identityHashCode(kk_array_get(receiver, 1, nil))))
}

private let runtimeAnyEntryEqualsOverride: @convention(c) (
    Int, Int, UnsafeMutablePointer<Int>?
) -> Int = { receiver, other, outThrown in
    outThrown?.pointee = 0
    guard let entry = runtimeMapEntryValues(rawValue: other) else { return 0 }
    return kk_array_get(receiver, 0, nil) == entry.key
        && kk_array_get(receiver, 1, nil) == entry.value ? 1 : 0
}

private let runtimeDeepStringThrowingOverride: KKFunctionEntryPoint1 = { receiver, outThrown in
    _ = kk_array_set(receiver, 1, kk_array_get(receiver, 1, nil) + 1, nil)
    outThrown?.pointee = kk_array_get(receiver, 0, nil)
    return 0
}

private let runtimeDeepStringCountingOverride: KKFunctionEntryPoint1 = { receiver, outThrown in
    outThrown?.pointee = 0
    _ = kk_array_set(receiver, 1, kk_array_get(receiver, 1, nil) + 1, nil)
    return kk_array_get(receiver, 0, nil)
}

private let runtimeCallableReferenceTarget: KKFunctionEntryPoint1 = { value, outThrown in
    outThrown?.pointee = 0
    return value
}

private let runtimeCallableReferenceOtherTarget: KKFunctionEntryPoint1 = { _, outThrown in
    outThrown?.pointee = 0
    return 0
}

@Suite(.runtimeIsolation(.all))
struct RuntimeAnyEqualityTests {
    private func boolValue(_ raw: Int) -> Bool {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: raw),
              let box = tryCast(pointer, to: RuntimeBoolBox.self)
        else {
            return false
        }
        return box.value
    }

    @Test
    func stableDeduplicationKeepsFirstRawAndTypedRepresentatives() {
        let first = runtimeMakeStringRaw("same")
        let second = runtimeMakeStringRaw("same")
        let different = runtimeMakeStringRaw("different")
        #expect(first != second)
        #expect(runtimeDeduplicatePreservingOrder([first, 42, second, different, 42]) == [first, 42, different])
        #expect(runtimeDeduplicatePreservingOrder([Int]()).isEmpty)

        let flatStorage = RuntimeFlatStringStorage("same")
        let otherStorage = RuntimeFlatStringStorage("same")
        func flatValue(_ storage: RuntimeFlatStringStorage) -> RuntimeValue {
            RuntimeValue(stringData: Int(bitPattern: storage.data),
                         length: storage.length, byteCount: storage.byteCount, hash: storage.hash)
        }
        withExtendedLifetime((flatStorage, otherStorage)) {
            let flat = flatValue(flatStorage)
            let tagged = RuntimeValue(raw: 42, anyFallbackTag: 9)
            let character = RuntimeValue(charScalar: 97)
            let result = runtimeDeduplicatePreservingOrder([
                flat, tagged, RuntimeValue(raw: first), character,
                flatValue(otherStorage), RuntimeValue(raw: 42), character,
            ])
            #expect(result.map(\.tag) == [RuntimeValue.stringTag, RuntimeValue.rawTag, RuntimeValue.charTag])
            #expect(result.map(\.payload0) == [flat.payload0, tagged.payload0, character.payload0])
            #expect(result.first?.payload1 == flat.payload1)
            #expect(result.first?.payload2 == flat.payload2)
            #expect(result.first?.payload3 == flat.payload3)
            #expect(result.map(\.anyFallbackTag) == [0, 9, 0])
            #expect(runtimeDeduplicatePreservingOrder([RuntimeValue]()).isEmpty)
        }
    }

    @Test
    func testListAndSetEqualityPreserveOrderAndCardinality() {
        func list(_ elements: [Int]) -> Int {
            registerRuntimeObject(RuntimeListBox(elements: elements))
        }
        func set(_ elements: [Int]) -> Int {
            registerRuntimeObject(RuntimeSetBox(elements: elements))
        }
        let null = runtimeNullSentinelInt
        let lhs = list([1, null, 3])
        let equal = list([1, null, 3])
        #expect(lhs != equal)
        #expect(runtimeValuesEqual(lhs, equal))
        #expect(!runtimeValuesEqual(lhs, list([3, null, 1])))
        #expect(!runtimeValuesEqual(lhs, list([1, null])))
        #expect(!runtimeValuesEqual(lhs, list([1, 2, 3])))
        #expect(runtimeValuesEqual(list([]), list([])))
        #expect(runtimeValuesEqual(list([lhs]), list([equal])))

        let setLhs = set([1, null, 3])
        let setEqual = set([3, null, 1])
        #expect(setLhs != setEqual)
        #expect(runtimeValuesEqual(setLhs, setEqual))
        #expect(!runtimeValuesEqual(setLhs, set([1, null])))
        #expect(!runtimeValuesEqual(setLhs, set([1, null, 4])))
        #expect(runtimeValuesEqual(set([]), set([])))

        #expect(runtimeValuesEqual(null, null))
        #expect(!runtimeValuesEqual(null, 0))
        #expect(!runtimeValuesEqual(0, null))
        #expect(!runtimeValuesEqual(null, lhs))
        #expect(!runtimeValuesEqual(lhs, null))
    }

    @Test
    func testObjectsEqualsPreservesOverrideNullAndThrownChannel() {
        let receiver = kk_object_new(1, 0x51_25)
        let other = kk_object_new(0, 0x51_25)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeObjectsNullEqualityOverride, to: Int.self)
        )
        var thrown = 123
        #expect(boolValue(__kk_objects_equals(receiver, runtimeNullSentinelInt, &thrown)))
        #expect(thrown == 0)
        #expect(!boolValue(__kk_objects_equals(receiver, other, &thrown)))
        #expect(thrown == 0)

        let exception = kk_illegal_state_exception_new()
        _ = kk_array_set(receiver, 0, exception, nil)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeObjectsThrowingEqualityOverride, to: Int.self)
        )
        #expect(!boolValue(__kk_objects_equals(receiver, other, &thrown)))
        #expect(thrown == exception)
    }

    @Test
    func testCheckedErasedStructuralEqualityPreservesOriginalOverrideFailure() {
        let exception = kk_illegal_state_exception_new()
        let receiver = kk_object_new(1, 0x51_29)
        let other = kk_object_new(0, 0x51_29)
        _ = kk_array_set(receiver, 0, exception, nil)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeObjectsThrowingEqualityOverride, to: Int.self)
        )
        var thrown = 123
        #expect(__kk_structural_eq_throwing(receiver, other, &thrown) == 0)
        #expect(thrown == exception)
        #expect(__kk_structural_eq_throwing(receiver, receiver, &thrown) == 0)
        #expect(thrown == exception)
        #expect(__kk_structural_eq_throwing(receiver, runtimeNullSentinelInt, &thrown) == 0)
        #expect(thrown == exception)
        #expect(__kk_structural_eq_throwing(runtimeNullSentinelInt, receiver, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_structural_eq_throwing(runtimeNullSentinelInt, runtimeNullSentinelInt, &thrown) == 1)
        #expect(thrown == 0)
        #expect(__kk_structural_eq_throwing(7, 7, &thrown) == kk_structural_eq(7, 7))
        #expect(thrown == 0)
    }

    @Test
    func testCheckedTaggedAnyEqualsPreservesChannelAndNumericKinds() {
        let failure = kk_illegal_state_exception_new()
        let receiver = kk_object_new(2, 0x51_43)
        _ = kk_array_set(receiver, 0, failure, nil)
        _ = kk_array_set(receiver, 1, 0, nil)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeListCountingThrowingEqualityOverride, to: Int.self)
        )
        var thrown = 123
        // Explicit equals must call a user override even for the same object
        // or null right, preserving the original failure and ignoring its
        // adversarial truthy return value.
        for rhs in [receiver, runtimeNullSentinelInt] {
            #expect(!boolValue(__kk_any_equals_throwing(receiver, 1, rhs, 1, &thrown)))
            #expect(thrown == failure)
        }
        #expect(kk_array_get(receiver, 1, nil) == 2)
        let leftList = registerRuntimeObject(RuntimeListBox(elements: [receiver]))
        let rightList = registerRuntimeObject(RuntimeListBox(elements: [receiver]))
        #expect(!boolValue(__kk_any_equals_throwing(leftList, 1, rightList, 1, &thrown)))
        #expect(thrown == failure)
        #expect(kk_array_get(receiver, 1, nil) == 3)
        #expect(boolValue(__kk_any_equals_throwing(leftList, 1, leftList, 1, &thrown)))
        #expect(thrown == 0)
        #expect(kk_array_get(receiver, 1, nil) == 3)
        let wideOne = Int(bitPattern: 0xDEAD_BEEF_0000_0001)
        let negativeZero = kk_box_double_nonnull(Int.min)
        let positiveZero = kk_box_double_nonnull(0)
        let nan = kk_box_double_nonnull(Int(bitPattern: 0x7FF8_0000_0000_0001))
        let cases: [(Int, Int, Int, Int, Bool)] = [
            (wideOne, 14, 1, 14, true),
            (kk_box_int_static(1), 1, kk_box_long(1), 1, false),
            (kk_box_bool(0), 1, 0, 14, false),
            (negativeZero, 1, negativeZero, 6, true),
            (positiveZero, 1, negativeZero, 6, false),
            (nan, 1, nan, 1, true),
        ]
        for (lhs, lhsTag, rhs, rhsTag, expected) in cases {
            #expect(boolValue(__kk_any_equals_throwing(lhs, lhsTag, rhs, rhsTag, &thrown)) == expected)
            #expect(thrown == 0)
            #expect(boolValue(kk_any_equals(lhs, lhsTag, rhs, rhsTag)) == expected)
        }
    }

    @Test
    func testCheckedListEqualityStopsAtFirstElementFailureAndPreservesIdentityRules() {
        let failure = kk_illegal_state_exception_new()
        func throwingObject(_ classID: Int) -> Int {
            let object = kk_object_new(2, classID)
            _ = kk_array_set(object, 0, failure, nil)
            _ = kk_array_set(object, 1, 0, nil)
            _ = kk_object_register_equals_override(
                object, unsafeBitCast(runtimeListCountingThrowingEqualityOverride, to: Int.self)
            )
            return object
        }
        func list(_ values: [Int]) -> Int {
            let array = kk_array_new(values.count)
            for (index, value) in values.enumerated() {
                _ = kk_array_set(array, index, value, nil)
            }
            return kk_list_of(array, values.count)
        }
        let first = throwingObject(0x51_41)
        let later = throwingObject(0x51_42)
        let left = list([first, later])
        let right = list([1, 2])
        var thrown = 123
        #expect(__kk_structural_eq_throwing(left, right, &thrown) == 0)
        #expect(thrown == failure)
        #expect(kk_array_get(first, 1, nil) == 1)
        #expect(kk_array_get(later, 1, nil) == 0)
        #expect(__kk_structural_eq_throwing(left, left, &thrown) == 1)
        #expect(thrown == 0)
        #expect(kk_array_get(first, 1, nil) == 1)
        #expect(__kk_structural_eq_throwing(list([first]), list([first]), &thrown) == 0)
        #expect(thrown == failure)
        #expect(kk_array_get(first, 1, nil) == 2)
        #expect(__kk_structural_eq_throwing(list([first]), list([runtimeNullSentinelInt]), &thrown) == 0)
        #expect(thrown == failure)
        #expect(kk_array_get(first, 1, nil) == 3)
        #expect(__kk_structural_eq_throwing(list([runtimeNullSentinelInt]), list([first]), &thrown) == 0)
        #expect(thrown == 0)
        #expect(kk_array_get(first, 1, nil) == 3)
        #expect(__kk_structural_eq_throwing(list([left]), list([right]), &thrown) == 0)
        #expect(thrown == failure)
        #expect(kk_array_get(first, 1, nil) == 4)
        #expect(kk_array_get(later, 1, nil) == 0)
    }

    @Test
    func testContentDeepEqualsPropagatesNestedElementOverride() {
        let exception = kk_illegal_state_exception_new()
        let receiver = kk_object_new(1, 0x51_27)
        _ = kk_array_set(receiver, 0, exception, nil)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeObjectsThrowingEqualityOverride, to: Int.self)
        )
        let other = kk_object_new(0, 0x51_28)
        func nested(_ value: Int) -> Int {
            let inner = kk_array_new(1)
            _ = kk_array_set(inner, 0, value, nil)
            let outer = kk_array_new(1)
            _ = kk_array_set(outer, 0, inner, nil)
            return outer
        }
        let left = nested(receiver)
        var thrown = 123
        _ = __kk_array_contentDeepEquals(left, nested(other), &thrown)
        #expect(thrown == exception)
        #expect(!boolValue(__kk_array_contentDeepEquals(left, nested(runtimeNullSentinelInt), &thrown)))
        #expect(thrown == 0)
        #expect(boolValue(__kk_array_contentDeepEquals(left, left, &thrown)))
        #expect(thrown == 0)
        _ = kk_object_register_equals_override(
            receiver, unsafeBitCast(runtimeObjectsNullEqualityOverride, to: Int.self)
        )
        #expect(!boolValue(__kk_array_contentDeepEquals(left, nested(runtimeNullSentinelInt), &thrown)))
        #expect(thrown == 0)
    }

    @Test
    func testObjectsEqualsCanonicalBoxedFloatingValues() {
        let floatNaN = kk_box_float(0x7fc0_0001)
        let otherFloatNaN = kk_box_float(0x7fc0_0002)
        let doubleNaN = kk_box_double_nonnull(0x7ff8_0000_0000_0001)
        let otherDoubleNaN = kk_box_double_nonnull(0x7ff8_0000_0000_0002)
        var thrown = 123
        #expect(boolValue(__kk_objects_equals(floatNaN, otherFloatNaN, &thrown)))
        #expect(thrown == 0)
        #expect(boolValue(__kk_objects_equals(doubleNaN, otherDoubleNaN, &thrown)))
        #expect(!boolValue(__kk_objects_equals(floatNaN, doubleNaN, &thrown)))
        #expect(boolValue(kk_any_equals(floatNaN, 0, otherFloatNaN, 0)))
        #expect(boolValue(kk_any_equals(doubleNaN, 0, otherDoubleNaN, 0)))
        #expect(boolValue(kk_any_member_equals(doubleNaN, otherDoubleNaN)))
        #expect(!boolValue(__kk_objects_equals(kk_box_float(0x8000_0000), kk_box_float(0), &thrown)))
        #expect(!boolValue(__kk_objects_equals(kk_box_double_nonnull(Int.min), kk_box_double_nonnull(0), &thrown)))
    }

    @Test
    func testContentDeepHashPropagatesNestedOverrideAndStops() {
        let exception = kk_illegal_state_exception_new()
        let throwing = kk_object_new(1, 0x51_29)
        _ = kk_array_set(throwing, 0, exception, nil)
        _ = kk_object_register_hashcode_override(
            throwing, unsafeBitCast(runtimeDeepHashThrowingOverride, to: Int.self)
        )
        let counting = kk_object_new(2, 0x51_30)
        _ = kk_array_set(counting, 0, 7, nil)
        _ = kk_array_set(counting, 1, 0, nil)
        _ = kk_object_register_hashcode_override(
            counting, unsafeBitCast(runtimeDeepHashCountingOverride, to: Int.self)
        )
        let inner = kk_array_new(2)
        _ = kk_array_set(inner, 0, throwing, nil)
        _ = kk_array_set(inner, 1, counting, nil)
        let outer = kk_array_new(1)
        _ = kk_array_set(outer, 0, inner, nil)
        var thrown = 123
        _ = __kk_array_contentDeepHashCode(outer, &thrown)
        #expect(thrown == exception)
        #expect(kk_array_get(counting, 1, nil) == 0)
        _ = kk_array_set(inner, 0, counting, nil)
        #expect(__kk_array_contentDeepHashCode(outer, &thrown) == 1216)
        #expect(thrown == 0)
        #expect(kk_array_get(counting, 1, nil) == 2)
        _ = kk_array_set(inner, 0, runtimeNullSentinelInt, nil)
        #expect(__kk_array_contentDeepHashCode(outer, &thrown) == 999)
        #expect(thrown == 0)
        #expect(kk_array_get(counting, 1, nil) == 3)
    }

    @Test
    func testAnyEqualsCanonicalizesRawFloatingNaNPayloads() {
        let doubleNaN = Int(bitPattern: UInt(0x7ff8_0000_0000_0001))
        let otherDoubleNaN = Int(bitPattern: UInt(0xfff8_0000_0000_0042))
        let floatNaN = Int(Int32(bitPattern: 0x7fc0_0001))
        let otherFloatNaN = Int(Int32(bitPattern: 0xffc0_0042))

        #expect(boolValue(kk_any_equals(doubleNaN, 6, otherDoubleNaN, 6)))
        #expect(boolValue(kk_any_equals(floatNaN, 5, otherFloatNaN, 5)))
        #expect(boolValue(kk_any_equals(doubleNaN, 6, kk_box_double_nonnull(otherDoubleNaN), 0)))
        #expect(!boolValue(kk_any_equals(Int.min, 6, 0, 6)))
        #expect(!boolValue(kk_any_equals(0, 6, 0, 1)))
        #expect(!boolValue(kk_any_equals(0, 5, 0, 6)))
        #expect(boolValue(kk_any_equals(runtimeNullSentinelInt, 6, runtimeNullSentinelInt, 6)))
    }

    @Test
    func testAnyEqualsDistinguishesPrimitiveKindsWithMatchingValues() {
        let oneAsDouble = kk_double_to_bits(1)

        #expect(!boolValue(kk_any_equals(1, 1, 1, 8)))
        #expect(!boolValue(kk_any_equals(1, 8, 1, 1)))
        #expect(!boolValue(kk_any_equals(49, 1, 49, 4)))
        #expect(!boolValue(kk_any_equals(49, 4, 49, 1)))
        #expect(!boolValue(kk_any_equals(oneAsDouble, 6, 1, 8)))
        #expect(!boolValue(kk_any_equals(1, 12, 1, 1)))
        #expect(!boolValue(kk_any_equals(1, 13, 1, 1)))
        #expect(!boolValue(kk_any_equals(1, 9, 1, 1)))

        #expect(boolValue(kk_any_equals(1, 1, 1, 1)))
        #expect(boolValue(kk_any_equals(1, 8, 1, 8)))
        #expect(boolValue(kk_any_equals(49, 4, 49, 4)))
        #expect(boolValue(kk_any_equals(oneAsDouble, 6, oneAsDouble, 6)))
    }

    @Test
    func testAnyEqualsDistinguishesBoxedSmallIntegerKinds() {
        let boxedByte = kk_box_byte_static(1)
        let boxedShort = kk_box_short_static(1)
        let boxedInt = kk_box_int_static(1)
        let boxedUInt = kk_box_uint_static(1)
        let boxedLong = kk_box_long_nonnull(1)
        let boxedChar = kk_box_char_static(49)

        #expect(!boolValue(kk_any_equals(boxedByte, 0, boxedInt, 0)))
        #expect(!boolValue(kk_any_equals(boxedShort, 0, boxedInt, 0)))
        #expect(!boolValue(kk_any_equals(boxedUInt, 0, boxedInt, 0)))
        #expect(!boolValue(kk_any_equals(boxedInt, 0, boxedLong, 0)))
        #expect(!boolValue(kk_any_equals(boxedChar, 0, boxedInt, 0)))
    }

    @Test
    func testUnregisteredRuntimeObjectUsesReferenceIdentity() {
        let classID = 0x51_11
        let first = kk_object_new(1, classID)
        let second = kk_object_new(1, classID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(second, 0, 7, nil)

        #expect(boolValue(kk_any_equals(first, 0, first, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, second, 0)))
    }

    @Test
    func callableReferenceEqualityUsesTargetAndCaptures() {
        func reference(target: Int, captures: [Int] = [], isProperty: Bool = false) -> Int {
            var thrown = 0
            let value = isProperty
                ? kk_object_new(1, 0x51_44)
                : kk_function_create_1(target, 0, &thrown)
            if isProperty {
                _ = kk_callable_ref_tag_kproperty(
                    value,
                    runtimeMakeStringRaw("p"),
                    runtimeMakeStringRaw("kotlin.Int"),
                    0
                )
            } else {
                _ = kk_callable_ref_tag_kfunction(
                    value,
                    runtimeMakeStringRaw("f"),
                    runtimeMakeStringRaw("kotlin.Int"),
                    1,
                    0
                )
            }
            let capturesRaw = captures.isEmpty
                ? runtimeNullSentinelInt
                : registerRuntimeObject(RuntimeListBox(elements: captures))
            __kk_callable_ref_set_identity(value, target, capturesRaw)
            return value
        }

        let target = unsafeBitCast(runtimeCallableReferenceTarget, to: Int.self)
        let otherTarget = unsafeBitCast(runtimeCallableReferenceOtherTarget, to: Int.self)
        let first = reference(target: target)
        let same = reference(target: target)
        let other = reference(target: otherTarget)
        let captured = reference(target: target, captures: [kk_box_int(7)])
        let sameCapture = reference(target: target, captures: [kk_box_int(7)])
        let otherCapture = reference(target: target, captures: [kk_box_int(8)])
        let firstProperty = reference(target: target, captures: [runtimeNullSentinelInt], isProperty: true)
        let sameProperty = reference(target: target, captures: [runtimeNullSentinelInt], isProperty: true)
        let differentPropertyCapture = reference(target: target, captures: [kk_box_int(7)], isProperty: true)

        #expect(boolValue(kk_any_equals(first, 0, same, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(same, 0))
        #expect(!boolValue(kk_any_equals(first, 0, other, 0)))
        #expect(boolValue(kk_any_equals(captured, 0, sameCapture, 0)))
        #expect(kk_any_hashCode(captured, 0) == kk_any_hashCode(sameCapture, 0))
        #expect(!boolValue(kk_any_equals(captured, 0, otherCapture, 0)))
        #expect(boolValue(kk_any_equals(firstProperty, 0, sameProperty, 0)))
        #expect(kk_any_hashCode(firstProperty, 0) == kk_any_hashCode(sameProperty, 0))
        #expect(!boolValue(kk_any_equals(firstProperty, 0, differentPropertyCapture, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, firstProperty, 0)))

        var thrown = 0
        let lambda = kk_function_create_1(target, 0, &thrown)
        let otherLambda = kk_function_create_1(target, 0, &thrown)
        #expect(!boolValue(kk_any_equals(lambda, 0, otherLambda, 0)))
    }

    @Test
    func equalCallableReferencesShareElementKeyHash() {
        // KUU-3691: `RuntimeElementKey.hash(into:)` must agree with its `==`,
        // which resolves callable references by identity content. Equal
        // references previously hashed by object identity and corrupted
        // hashed collections ("Duplicate keys of type 'RuntimeElementKey'").
        var thrown = 0
        let target = unsafeBitCast(runtimeCallableReferenceTarget, to: Int.self)
        func reference() -> Int {
            let value = kk_function_create_1(target, 0, &thrown)
            _ = kk_callable_ref_tag_kfunction(
                value,
                runtimeMakeStringRaw("f"),
                runtimeMakeStringRaw("kotlin.Int"),
                1,
                0
            )
            __kk_callable_ref_set_identity(value, target, runtimeNullSentinelInt)
            return value
        }
        let first = reference()
        let same = reference()

        #expect(RuntimeElementKey(value: first) == RuntimeElementKey(value: same))
        #expect(RuntimeElementKey(value: first).hashValue == RuntimeElementKey(value: same).hashValue)
    }

    @Test
    func adaptedCallableReferenceIdentityDoesNotExposeKCallable() {
        func reference(target: Int, arity: Int, captures: [Int] = []) -> Int {
            var thrown = 0
            let value = kk_function_create_1(target, 0, &thrown)
            let capturesRaw = captures.isEmpty
                ? runtimeNullSentinelInt
                : registerRuntimeObject(RuntimeListBox(elements: captures))
            __kk_callable_adapter_set_identity(value, 0, target, capturesRaw, arity, 0, 0)
            return value
        }

        let target = unsafeBitCast(runtimeCallableReferenceTarget, to: Int.self)
        let otherTarget = unsafeBitCast(runtimeCallableReferenceOtherTarget, to: Int.self)
        let capture = kk_object_new(0, 0x51_45)
        let otherCapture = kk_object_new(0, 0x51_45)
        let first = reference(target: target, arity: 3, captures: [capture])
        let same = reference(target: target, arity: 3, captures: [capture])
        let differentArity = reference(target: target, arity: 1, captures: [capture])
        let differentCapture = reference(target: target, arity: 3, captures: [otherCapture])
        let differentTarget = reference(target: otherTarget, arity: 3, captures: [capture])
        var thrown = 0
        let copied = kk_function_create_1(target, 0, &thrown)
        __kk_function_copy_description(first, copied)

        #expect(boolValue(kk_any_equals(first, 0, same, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(same, 0))
        #expect(!boolValue(kk_any_equals(first, 0, differentArity, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, differentCapture, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, differentTarget, 0)))
        #expect(boolValue(kk_any_equals(first, 0, copied, 0)))
        #expect(runtimeCallableRoots().contains(capture))
        #expect(__kk_kcallable_is_runtime(first) == 0)
    }

    // KUU-2940: `fun interface` SAM adapters built from callable references get
    // JVM `FunctionAdapter` equality — equal when the other operand implements
    // the same interface and holds an equal function delegate; a raw callable
    // reference or a wrapper of another interface is never equal.
    @Test
    func samAdapterEqualityUsesInterfaceTargetAndCaptures() {
        let ifaceID = 0x51_40
        let otherIfaceID = 0x51_41
        let wrapperClassID = 0x51_42
        let otherWrapperClassID = 0x51_43
        _ = kk_type_register_iface(wrapperClassID, ifaceID)
        _ = kk_type_register_iface(otherWrapperClassID, otherIfaceID)
        func samWrapper(
            classID: Int = wrapperClassID,
            interfaceID: Int = ifaceID,
            target: Int,
            captures: [Int] = []
        ) -> Int {
            let value = kk_object_new(1, classID)
            let capturesRaw = captures.isEmpty
                ? runtimeNullSentinelInt
                : registerRuntimeObject(RuntimeListBox(elements: captures))
            __kk_sam_adapter_set_identity(value, interfaceID, target, capturesRaw, 0, 0)
            return value
        }

        let target = unsafeBitCast(runtimeCallableReferenceTarget, to: Int.self)
        let otherTarget = unsafeBitCast(runtimeCallableReferenceOtherTarget, to: Int.self)
        let first = samWrapper(target: target)
        let same = samWrapper(target: target)
        let other = samWrapper(target: otherTarget)
        let captured = samWrapper(target: target, captures: [kk_box_int(7)])
        let sameCapture = samWrapper(target: target, captures: [kk_box_int(7)])
        let otherCapture = samWrapper(target: target, captures: [kk_box_int(8)])
        let otherIface = samWrapper(classID: otherWrapperClassID, interfaceID: otherIfaceID, target: target)

        #expect(boolValue(kk_any_equals(first, 0, same, 0)))
        #expect(boolValue(kk_any_equals(same, 0, first, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(same, 0))
        #expect(!boolValue(kk_any_equals(first, 0, other, 0)))
        #expect(boolValue(kk_any_equals(captured, 0, sameCapture, 0)))
        #expect(kk_any_hashCode(captured, 0) == kk_any_hashCode(sameCapture, 0))
        #expect(!boolValue(kk_any_equals(captured, 0, otherCapture, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, otherIface, 0)))
        #expect(!boolValue(kk_any_equals(otherIface, 0, first, 0)))

        // A SAM adapter is not equal to the raw callable reference it wraps,
        // but shares its delegate hash code (JVM FunctionAdapter contract).
        var thrown = 0
        let rawRef = kk_function_create_1(target, 0, &thrown)
        _ = kk_callable_ref_tag_kfunction(
            rawRef, runtimeMakeStringRaw("f"), runtimeMakeStringRaw("kotlin.Unit"), 0, 0
        )
        __kk_callable_ref_set_identity(rawRef, target, runtimeNullSentinelInt)
        #expect(!boolValue(kk_any_equals(first, 0, rawRef, 0)))
        #expect(!boolValue(kk_any_equals(rawRef, 0, first, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(rawRef, 0))

        // An object that implements the interface but carries no adapter
        // identity is not equal (it is not a FunctionAdapter on the JVM).
        let plainImpl = kk_object_new(1, wrapperClassID)
        #expect(!boolValue(kk_any_equals(first, 0, plainImpl, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, runtimeNullSentinelInt, 0)))
    }

    @Test
    func testDataClassFieldMaskIgnoresBodyPropertySlotsInEqualityAndHash() {
        let classID = 0x51_20
        _ = kk_runtime_register_data_class(classID)
        // Slot 0 models a primary-constructor property, slot 1 a body property.
        _ = kk_runtime_register_data_class_fields(classID, 0b01)
        let first = kk_object_new(2, classID)
        let second = kk_object_new(2, classID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(second, 0, 7, nil)
        _ = kk_array_set(first, 1, 100, nil)
        _ = kk_array_set(second, 1, 200, nil)

        #expect(boolValue(kk_any_equals(first, 0, second, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(second, 0))

        _ = kk_array_set(second, 0, 8, nil)
        #expect(!boolValue(kk_any_equals(first, 0, second, 0)))
    }

    @Test
    func testRegisteredDataClassKeepsStructuralEquality() {
        let classID = 0x51_12
        _ = kk_runtime_register_data_class(classID)
        let first = kk_object_new(1, classID)
        let second = kk_object_new(1, classID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(second, 0, 7, nil)

        #expect(boolValue(kk_any_equals(first, 0, second, 0)))

        _ = kk_array_set(second, 0, 8, nil)
        #expect(!boolValue(kk_any_equals(first, 0, second, 0)))
    }

    @Test
    func testRegisteredEqualsOverrideWinsAfterTypeErasure() {
        let classID = 0x51_13
        let first = kk_object_new(2, classID)
        let second = kk_object_new(2, classID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(first, 1, 1, nil)
        _ = kk_array_set(second, 0, 7, nil)
        _ = kk_array_set(second, 1, 2, nil)
        _ = kk_object_register_equals_override(
            first,
            unsafeBitCast(runtimeAnyEqualityOverride, to: Int.self)
        )

        #expect(boolValue(kk_any_equals(first, 0, second, 0)))
        #expect(kk_structural_eq(first, second) == 1)
    }

    @Test
    func testResultBoxesUseValueEqualityAcrossErasedAnyPaths() {
        let success = runtimeResultSuccess(42)
        let sameSuccess = runtimeResultSuccess(42)
        let otherSuccess = runtimeResultSuccess(43)
        let exception = kk_illegal_state_exception_new()
        let failure = runtimeResultFailure(exception)
        let sameFailure = runtimeResultFailure(exception)
        let otherFailure = runtimeResultFailure(kk_illegal_state_exception_new())

        #expect(boolValue(kk_any_equals(success, 1, sameSuccess, 1)))
        #expect(boolValue(__kk_objects_equals(success, sameSuccess, nil)))
        #expect(!boolValue(kk_any_equals(success, 1, otherSuccess, 1)))
        #expect(!boolValue(kk_any_equals(success, 1, failure, 1)))
        #expect(boolValue(kk_any_equals(failure, 1, sameFailure, 1)))
        #expect(!boolValue(kk_any_equals(failure, 1, otherFailure, 1)))
    }

    // Tuples allocated for Kotlin's `Pair`/`Triple` carry a nominal type ID, so
    // they compare and hash by their components even when they reach the
    // runtime through `Any` (set membership, map keys) rather than the Kotlin
    // `equals` written in `Tuples.kt`.
    @Test
    func testTaggedPairAndTripleCompareAndHashStructurally() {
        let first = kk_pair_new(1, 2)
        let second = kk_pair_new(1, 2)
        let different = kk_pair_new(1, 3)

        #expect(boolValue(kk_any_equals(first, 0, second, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, different, 0)))
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(second, 0))

        let triple = kk_triple_new(1, 2, 3)
        let sameTriple = kk_triple_new(1, 2, 3)
        let otherTriple = kk_triple_new(1, 2, 4)

        #expect(boolValue(kk_any_equals(triple, 0, sameTriple, 0)))
        #expect(!boolValue(kk_any_equals(triple, 0, otherTriple, 0)))
        #expect(kk_any_hashCode(triple, 0) == kk_any_hashCode(sameTriple, 0))

        #expect(!boolValue(kk_any_equals(first, 0, triple, 0)))
    }

    @Test
    func tripleAccessorsPreserveRawFieldsAndNominalIdentity() {
        let object = registerRuntimeObject(RuntimeStringBox("triple"))
        let boxed = kk_box_long_nonnull(Int.min)
        let fields = [object, boxed, runtimeNullSentinelInt, 0]
        for index in fields.indices {
            let expected = (0..<3).map { fields[(index + $0) % fields.count] }
            let triple = kk_triple_new(expected[0], expected[1], expected[2])
            #expect(kk_triple_first(triple) == expected[0])
            #expect(kk_triple_second(triple) == expected[1])
            #expect(kk_triple_third(triple) == expected[2])
            #expect(runtimeObjectTypeID(rawValue: triple) == runtimeTripleNominalTypeID)
        }
    }

    @Test
    func testMapEntryCompareAndHashStructurallyAcrossEntryKinds() {
        let readOnly = runtimeMapEntryNew(key: 7, value: 8)
        let sameReadOnly = runtimeMapEntryNew(key: 7, value: 8)
        let otherKey = runtimeMapEntryNew(key: 9, value: 8)
        let otherValue = runtimeMapEntryNew(key: 7, value: 10)

        let firstMap = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [8]))
        let secondMap = registerRuntimeObject(RuntimeMapBox(keys: [7], values: [8]))
        let mutableEntry = runtimeMutableMapEntryNew(mapRaw: firstMap, key: 7, value: 8)
        let sameMutableEntry = runtimeMutableMapEntryNew(mapRaw: secondMap, key: 7, value: 8)

        #expect(kk_structural_eq(readOnly, sameReadOnly) == 1)
        #expect(kk_structural_eq(mutableEntry, sameMutableEntry) == 1)
        #expect(kk_structural_eq(readOnly, mutableEntry) == 1)
        #expect(kk_structural_eq(mutableEntry, readOnly) == 1)
        #expect(kk_structural_eq(readOnly, otherKey) == 0)
        #expect(kk_structural_eq(readOnly, otherValue) == 0)

        #expect(kk_any_hashCode(readOnly, 0) == kk_any_hashCode(sameMutableEntry, 0))
        let firstKey = RuntimeElementKey(value: readOnly)
        let secondKey = RuntimeElementKey(value: sameMutableEntry)
        #expect(firstKey == secondKey)
        #expect(firstKey.hashValue == secondKey.hashValue)

        _ = kk_mutable_map_put(secondMap, 7, 11, nil)
        #expect(kk_structural_eq(mutableEntry, sameMutableEntry) == 0)
    }

    @Test
    func testNativeEntryEqualityReadsSourceGettersWithoutReplacingCustomHash() {
        let entryInterface = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
        let native = runtimeMapEntryNew(key: 7, value: 8)
        for (hash, expected) in [(runtimeAnyHashCodeOverride, 7), (runtimeAnyEntryHashOverride, 15)] {
            let source = kk_object_new(2, 0x51_21)
            _ = kk_array_set(source, 0, 7, nil)
            _ = kk_array_set(source, 1, 8, nil)
            _ = kk_object_register_equals_override(
                source, unsafeBitCast(runtimeAnyEntryEqualsOverride, to: Int.self)
            )
            _ = kk_object_register_hashcode_override(source, unsafeBitCast(hash, to: Int.self))
            let originalHash = RuntimeElementKey(value: source).hashValue
            _ = kk_object_register_itable_iface(source, Int(entryInterface), 0)
            _ = kk_object_register_itable_method(
                source, 0, 0, unsafeBitCast(runtimeAnyHashCodeOverride, to: Int.self)
            )
            _ = kk_object_register_itable_method(
                source, 0, 1, unsafeBitCast(runtimeAnyEntryValueGetter, to: Int.self)
            )
            #expect(kk_structural_eq(native, source) == 1)
            #expect(kk_structural_eq(source, native) == 1)
            #expect(kk_structural_eq(runtimeMapEntryNew(key: 9, value: 8), source) == 0)
            #expect(kk_any_hashCode(source, 0) == expected)
            if expected == 7 {
                #expect(RuntimeElementKey(value: source).hashValue == originalHash)
            }
            if expected == 15 {
                let nativeKey = RuntimeElementKey(value: native)
                let sourceKey = RuntimeElementKey(value: source)
                #expect(nativeKey.hashValue == sourceKey.hashValue)
                #expect(Set([nativeKey]).contains(sourceKey))
                #expect(Set([sourceKey]).contains(nativeKey))
                #expect([nativeKey: "entry"][sourceKey] == "entry")
            }
        }
        // Different contents with equal Java hashes still feed distinct content
        // to the randomized internal hasher (the KUU-812 collision boundary).
        let collisionFirst = runtimeMapEntryNew(key: registerRuntimeObject(RuntimeStringBox("Aa")), value: 8)
        let collisionSecond = runtimeMapEntryNew(key: registerRuntimeObject(RuntimeStringBox("BB")), value: 8)
        #expect(kk_any_hashCode(collisionFirst, 0) == kk_any_hashCode(collisionSecond, 0))
        #expect(RuntimeElementKey(value: collisionFirst).hashValue != RuntimeElementKey(value: collisionSecond).hashValue)
    }

    @Test
    func checkedErasedStringPreservesRuntimeThrowableRenderingAndOverridePrecedence() {
        let raw = runtimeAllocateThrowable(message: "checked throwable")
        let direct = extractString(from: kk_any_member_to_string(raw))
        var thrown = 123
        #expect(extractString(from: __kk_any_to_string_throwing(raw, 1, &thrown)) == direct)
        #expect(thrown == 0)
        #expect(direct?.contains("checked throwable") == true)

        let override: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, thrown in
            thrown?.pointee = 0
            return runtimeMakeStringRaw("registered override")
        }
        _ = kk_object_register_any_to_string(raw, unsafeBitCast(override, to: Int.self))
        #expect(extractString(from: __kk_any_to_string_throwing(raw, 1, &thrown)) == "registered override")
        #expect(thrown == 0)
        #expect(extractString(from: kk_any_member_to_string(raw)) == direct)
    }

    @Test
    func testContentDeepStringPropagatesNestedOverrideWithoutRetry() {
        let exception = kk_illegal_state_exception_new()
        let throwing = kk_object_new(2, 0x51_31)
        _ = kk_array_set(throwing, 0, exception, nil)
        _ = kk_array_set(throwing, 1, 0, nil)
        _ = kk_object_register_any_to_string(
            throwing, unsafeBitCast(runtimeDeepStringThrowingOverride, to: Int.self)
        )
        let counting = kk_object_new(2, 0x51_32)
        let text = registerRuntimeObject(RuntimeStringBox("element"))
        _ = kk_array_set(counting, 0, text, nil)
        _ = kk_array_set(counting, 1, 0, nil)
        _ = kk_object_register_any_to_string(
            counting, unsafeBitCast(runtimeDeepStringCountingOverride, to: Int.self)
        )
        let inner = kk_array_new(2)
        _ = kk_array_set(inner, 0, throwing, nil)
        _ = kk_array_set(inner, 1, counting, nil)
        let outer = kk_array_new(1)
        _ = kk_array_set(outer, 0, inner, nil)
        var thrown = 123
        _ = __kk_array_contentDeepToString(outer, &thrown)
        #expect(thrown == exception)
        #expect(kk_array_get(throwing, 1, nil) == 1)
        #expect(kk_array_get(counting, 1, nil) == 0)
        _ = kk_array_set(inner, 0, counting, nil)
        #expect(extractString(from: __kk_array_contentDeepToString(outer, &thrown)) == "[[element, element]]")
        #expect(thrown == 0)
        #expect(kk_array_get(counting, 1, nil) == 2)
        _ = kk_array_set(inner, 0, runtimeNullSentinelInt, nil)
        #expect(extractString(from: __kk_array_contentDeepToString(outer, &thrown)) == "[[null, element]]")
        #expect(thrown == 0)
        #expect(kk_array_get(counting, 1, nil) == 3)
        #expect(extractString(from: __kk_array_contentDeepToString(outer, nil)) == "[[null, element]]")
        #expect(kk_array_get(counting, 1, nil) == 4)
    }

    @Test
    func testIdentityEntryHashAndProtectedMembershipUseSourceGetters() throws {
        let key = registerRuntimeObject(RuntimeStringBox("identity-key"))
        let value = registerRuntimeObject(RuntimeStringBox("identity-value"))
        let map = kk_object_new(0, Int(runtimeStableNominalTypeID(fqName: "java.util.IdentityHashMap")))
        _ = kk_identity_hash_map_init(map)
        _ = kk_mutable_map_put(map, key, value, nil)
        let entries = try #require(runtimeSetBox(from: kk_map_entries(map)))
        let native = try #require(entries.elements.first)
        let entryInterface = runtimeStableNominalTypeID(fqName: "kotlin.collections.Map.Entry")
        let source = kk_object_new(2, 0x51_26)
        _ = kk_array_set(source, 0, key, nil)
        _ = kk_array_set(source, 1, value, nil)
        _ = kk_type_register_iface(0x51_26, Int(entryInterface))
        _ = kk_object_register_itable_iface(source, Int(entryInterface), 0)
        _ = kk_object_register_itable_method(source, 0, 0, unsafeBitCast(runtimeAnyHashCodeOverride, to: Int.self))
        _ = kk_object_register_itable_method(source, 0, 1, unsafeBitCast(runtimeAnyEntryValueGetter, to: Int.self))
        _ = kk_object_register_equals_override(source, unsafeBitCast(runtimeAnyEntryEqualsOverride, to: Int.self))
        _ = kk_object_register_hashcode_override(source, unsafeBitCast(runtimeAnyEntryIdentityHashOverride, to: Int.self))
        #expect(kk_structural_eq(native, source) == 1)
        #expect(kk_any_hashCode(native, 0) == kk_any_hashCode(source, 0))
        let nativeKey = RuntimeElementKey(value: native)
        let sourceKey = RuntimeElementKey(value: source)
        #expect(nativeKey.hashValue == sourceKey.hashValue)
        #expect(Set([nativeKey]).contains(sourceKey))
        #expect(Set([sourceKey]).contains(nativeKey))
        #expect([nativeKey: "entry"][sourceKey] == "entry")
        #expect(entries.contains(rawValue: source))

        let ordinary = registerRuntimeObject(RuntimeMapBox(keys: [key], values: [value]))
        let ordinaryEntries = try #require(runtimeSetBox(from: kk_map_entries(ordinary)))
        #expect(ordinaryEntries.contains(rawValue: source))
        let equalKey = registerRuntimeObject(RuntimeStringBox("identity-key"))
        let equalValue = registerRuntimeObject(RuntimeStringBox("identity-value"))
        _ = kk_array_set(source, 0, equalKey, nil)
        _ = kk_array_set(source, 1, equalValue, nil)
        #expect(!entries.contains(rawValue: source))
        #expect(ordinaryEntries.contains(rawValue: source))
    }

    // KUU-4447: MutableMap.entries.remove must match contains() — an entry
    // equal by key+value removes the pair even when the entry object comes
    // from a different map (JVM EntrySet.remove uses matchValue=true).
    @Test
    func testEntriesRemoveMatchesEquivalentEntryByKeyAndValue() throws {
        let keyB = registerRuntimeObject(RuntimeStringBox("b"))
        let keyC = registerRuntimeObject(RuntimeStringBox("c"))
        let map = registerRuntimeObject(RuntimeMapBox(keys: [keyB, keyC], values: [3, 4]))
        let entriesRaw = kk_map_entries(map)
        let entries = try #require(runtimeSetBox(from: entriesRaw))

        // An equivalent entry minted by a different map removes the pair.
        let foreignKeyC = registerRuntimeObject(RuntimeStringBox("c"))
        let foreign = registerRuntimeObject(RuntimeMapBox(keys: [foreignKeyC], values: [4]))
        let foreignEntry = try #require(
            runtimeSetBox(from: kk_map_entries(foreign))?.elements.first
        )
        var thrown = 0
        #expect(kk_mutable_set_remove(entriesRaw, foreignEntry, &thrown) == 1)
        #expect(thrown == 0)
        #expect(runtimeMapBox(from: map)?.index(ofRawKey: keyC) == nil)
        #expect(runtimeMapBox(from: map)?.index(ofRawKey: keyB) != nil)

        // Same key with a different value must not remove (matchValue).
        let mismatchKey = registerRuntimeObject(RuntimeStringBox("b"))
        let mismatchValue = registerRuntimeObject(RuntimeStringBox("nope"))
        let mismatchForeign = registerRuntimeObject(
            RuntimeMapBox(keys: [mismatchKey], values: [mismatchValue])
        )
        let mismatchEntry = try #require(
            runtimeSetBox(from: kk_map_entries(mismatchForeign))?.elements.first
        )
        #expect(kk_mutable_set_remove(entriesRaw, mismatchEntry, &thrown) == 0)
        #expect(runtimeMapBox(from: map)?.index(ofRawKey: keyB) != nil)

        // A detached immutable Map.Entry (mutableMapRaw == 0) also removes.
        let detachedKey = registerRuntimeObject(RuntimeStringBox("b"))
        let detachedEntry = runtimeMapEntryNew(key: detachedKey, value: 3)
        #expect(kk_mutable_set_remove(entriesRaw, detachedEntry, &thrown) == 1)
        #expect(runtimeMapBox(from: map)?.isEmpty == true)
    }

    // Pairs the runtime allocates for its own plumbing (comparator pairs and
    // the like) stay untagged and keep reference identity, so they never look
    // like a Kotlin `Pair` to `is`/`==`.
    @Test
    func testUntaggedRuntimePairKeepsReferenceIdentity() {
        let first = registerRuntimeObject(RuntimePairBox(first: 1, second: 2))
        let second = registerRuntimeObject(RuntimePairBox(first: 1, second: 2))

        #expect(boolValue(kk_any_equals(first, 0, first, 0)))
        #expect(!boolValue(kk_any_equals(first, 0, second, 0)))
    }

    // Hashed collections and list searches go through runtimeValuesEqual /
    // runtimeElementKeyHash, which must follow Any.equals/hashCode: plain
    // classes by identity, data classes structurally.
    @Test
    func testCollectionKeysUseIdentityForPlainClassesAndStructureForDataClasses() {
        let plainID = 0x51_14
        let first = kk_object_new(1, plainID)
        let second = kk_object_new(1, plainID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(second, 0, 7, nil)
        #expect(!runtimeValuesEqual(first, second))
        #expect(runtimeValuesEqual(first, first))
        #expect(RuntimeElementKey(value: first) != RuntimeElementKey(value: second))

        let dataID = 0x51_15
        _ = kk_runtime_register_data_class(dataID)
        let dataFirst = kk_object_new(1, dataID)
        let dataSecond = kk_object_new(1, dataID)
        _ = kk_array_set(dataFirst, 0, 7, nil)
        _ = kk_array_set(dataSecond, 0, 7, nil)
        #expect(runtimeValuesEqual(dataFirst, dataSecond))
        #expect(RuntimeElementKey(value: dataFirst) == RuntimeElementKey(value: dataSecond))
    }

    @Test
    func hashSetProbesOncePerInsertionWithoutResizing() {
        let set = RuntimeSetBox(capacity: 8)
        // Seed the index so an empty dictionary cannot skip the lookup.
        #expect(set.insert(rawValue: kk_box_int(1)))
        let first = kk_object_new(2, 0x51_33)
        let equal = kk_object_new(2, 0x51_33)
        for object in [first, equal] {
            _ = kk_array_set(object, 0, 7, nil)
            _ = kk_array_set(object, 1, 0, nil)
            _ = kk_object_register_equals_override(object, unsafeBitCast(runtimeAnyEqualityOverride, to: Int.self))
            _ = kk_object_register_hashcode_override(object, unsafeBitCast(runtimeDeepHashCountingOverride, to: Int.self))
        }

        #expect(set.insert(rawValue: first))
        #expect(kk_array_get(first, 1, nil) == 1)
        #expect(!set.insert(rawValue: equal))
        #expect(kk_array_get(equal, 1, nil) == 1)
        #expect(set.modCount == 2)
        #expect(set.rawValue(at: 1) == first)
        #expect(set.remove(rawValue: equal))
        #expect(set.count == 1)
    }

    @Test
    func testCollectionKeysHonorRegisteredEqualsAndHashCodeOverrides() {
        let classID = 0x51_16
        let first = kk_object_new(2, classID)
        let second = kk_object_new(2, classID)
        _ = kk_array_set(first, 0, 7, nil)
        _ = kk_array_set(first, 1, 1, nil)
        _ = kk_array_set(second, 0, 7, nil)
        _ = kk_array_set(second, 1, 2, nil)
        for object in [first, second] {
            _ = kk_object_register_equals_override(
                object,
                unsafeBitCast(runtimeAnyEqualityOverride, to: Int.self)
            )
            _ = kk_object_register_hashcode_override(
                object,
                unsafeBitCast(runtimeAnyHashCodeOverride, to: Int.self)
            )
        }

        #expect(runtimeValuesEqual(first, second))
        let firstKey = RuntimeElementKey(value: first)
        let secondKey = RuntimeElementKey(value: second)
        #expect(firstKey == secondKey)
        #expect(firstKey.hashValue == secondKey.hashValue)
        #expect(Set([firstKey, secondKey]).count == 1)
    }

    @Test
    func testCharScalarKeyDoesNotMatchIntOrLongOfSameCode() {
        let charKey = RuntimeElementKey(runtimeValue: RuntimeValue(charScalar: 97))
        #expect(charKey == RuntimeElementKey(value: kk_box_char(97)))
        #expect(charKey == RuntimeElementKey(runtimeValue: RuntimeValue(charScalar: 97)))
        #expect(charKey != RuntimeElementKey(value: kk_box_int(97)))
        #expect(charKey != RuntimeElementKey(value: kk_box_long(97)))
        #expect(Set([charKey, RuntimeElementKey(value: kk_box_int(97))]).count == 2)
    }

    @Test
    func signedIntTagPreservesValueClassNominalEquality() {
        let classID = Int(runtimeStableNominalTypeID(fqName: "test.SignedIntValueClass"))
        let lhs = kk_tag_value_class_box(kk_box_int_static(1), classID)
        let rhs = kk_tag_value_class_box(kk_box_int_static(1), classID)

        #expect(!boolValue(kk_any_equals(lhs, 14, 1, 14)))
        #expect(boolValue(kk_any_equals(lhs, 14, rhs, 14)))
        #expect(boolValue(kk_any_equals(kk_box_int_static(1), 14, 1, 14)))

        let wideOne = Int(bitPattern: 0xDEAD_BEEF_0000_0001)
        #expect(boolValue(kk_any_equals(wideOne, 14, 1, 14)))
        #expect(boolValue(kk_any_equals(wideOne, 14, kk_box_int_static(wideOne), 14)))
        #expect(boolValue(kk_any_equals(kk_box_int_static(wideOne), 14, kk_box_int_static(1), 14)))
    }

    @Test
    func testBigDecimalBoxesUseScaleAndValueEquality() {
        func decimal(_ text: String) -> Int {
            registerRuntimeObject(RuntimeBigNumberBox(value: text, kind: .decimal))
        }
        let same = decimal("1.10")
        let equal = decimal("1.10")
        let differentScale = decimal("1.1")
        let differentScaleUp = decimal("1.100")
        let differentValue = decimal("1.11")
        let negative = decimal("-1.10")

        #expect(kk_structural_eq(same, equal) == 1)
        #expect(kk_structural_ne(same, equal) == 0)
        #expect(runtimeValuesEqual(same, equal))
        #expect(kk_structural_eq(same, differentScale) == 0)
        #expect(kk_structural_eq(same, differentScaleUp) == 0)
        #expect(kk_structural_eq(same, differentValue) == 0)
        #expect(kk_structural_eq(negative, decimal("-1.10")) == 1)
        #expect(kk_structural_eq(negative, same) == 0)
        #expect(kk_structural_eq(same, runtimeNullSentinelInt) == 0)
        #expect(kk_structural_eq(runtimeNullSentinelInt, runtimeNullSentinelInt) == 1)
    }
}
#endif
