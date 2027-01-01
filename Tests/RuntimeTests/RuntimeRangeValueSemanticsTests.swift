@testable import Runtime
import RuntimeABI
import Testing

/// Runtime contracts for typed range value equality and hashing.
@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeRangeValueSemanticsTests {
    @Test(arguments: [false, true], Array(0..<4))
    func signedRangeCountAndReadEntriesPreserveOrder(long: Bool, mode: Int) throws {
        let starts = [1, 5, 5, 1], ends = [5, 1, 1, 5], steps = [2, -2, 2, -2]
        let expected = mode == 0 ? [1, 3, 5] : (mode == 1 ? [5, 3, 1] : [])
        var thrown = 999
        let range = long
            ? __kk_long_progression_fromClosedRange(0, starts[mode], ends[mode], steps[mode], &thrown)
            : __kk_int_progression_fromClosedRange(0, starts[mode], ends[mode], steps[mode], &thrown)
        #expect(thrown == 0)
        let root = RuntimeGCRootedValue(range)
        defer { withExtendedLifetime(root) {} }
        let operations: [(Int, Int, UnsafeMutablePointer<Int>?) -> Int] = [
            kk_range_take, kk_range_drop, kk_long_range_take, kk_long_range_drop,
        ]
        func values(_ raw: Int) -> [Int] {
            runtimeTestListElements(raw).map { long ? kk_unbox_long($0) : kk_unbox_int($0) }
        }
        for (index, apply) in operations.enumerated() where (index >= 2) == long {
            let take = index.isMultiple(of: 2)
            thrown = 999
            #expect(values(apply(range, -3, &thrown)).isEmpty)
            let exception = try #require(runtimeThrowableBox(from: thrown))
            #expect(exception is RuntimeIllegalArgumentExceptionBox)
            #expect(exception.message == "Requested element count -3 is less than zero.")
            #expect(values(apply(range, 2, &thrown)) == (take ? Array(expected.prefix(2)) : Array(expected.dropFirst(2))))
            #expect(thrown == 0)
            #expect(values(apply(range, 0, nil)) == (take ? [] : expected))
            #expect(values(apply(range, -3, nil)).isEmpty)
            if long {
                // Legacy long entry establishes count error before resolving the handle.
                #expect(values(apply(0, -3, &thrown)).isEmpty)
                #expect(runtimeThrowableBox(from: thrown)?.message == "Requested element count -3 is less than zero.")
            }
        }
        #expect(kk_range_isEmpty(range) == (expected.isEmpty ? 1 : 0))
        #expect(values(long ? kk_long_range_sorted(range) : kk_range_sorted(range)) == expected.sorted())
        let average = kk_bits_to_double(long ? kk_long_range_average(range) : kk_range_average(range))
        #expect(expected.isEmpty ? average.isNaN : average == 3.0)
    }

    @Test func intRangeBoxProbeRequiresARegisteredIntRange() {
        let closed = kk_op_rangeTo(-2, 3)
        let open = __kk_op_rangeUntil(-2, 3)
        let empty = __kk_op_rangeUntil(0, Int(Int32.min))
        for raw in [closed, open, empty] {
            #expect(__kk_int_range_box_or_null(raw) == raw)
            #expect(__kk_floating_range_contains_or_null(raw, 1) == runtimeNullSentinelInt)
        }
        #expect(kk_range_contains(closed, kk_box_int(3)) == 1)
        #expect(kk_range_contains(open, kk_box_int(3)) == 0)
        #expect(kk_range_isEmpty(empty) == 1)
        for kind in RuntimeRangeKind.allCases where kind != .intRange {
            let raw = registerRuntimeObject(RuntimeRangeBox(first: 1, last: 3, step: 1, kind: kind))
            #expect(__kk_int_range_box_or_null(raw) == runtimeNullSentinelInt)
        }
        let nominal = Int(runtimeStableNominalTypeID(fqName: "kotlin.ranges.IntRange"))
        for raw in [runtimeNullSentinelInt, 0, 1, Int.max, kk_object_new(5, nominal), kk_box_int(1),
                    __kk_double_rangeUntil(0, 0), __kk_float_rangeUntil(0, 0)] {
            #expect(__kk_int_range_box_or_null(raw) == runtimeNullSentinelInt)
        }
    }

    @Test func intRangeEndpointProbeKeepsWidthAndOverflowContracts() throws {
        let rows: [((Int, Int) -> Int, Int)] = [
            (kk_op_rangeTo, Int(Int32.max)), (kk_long_rangeTo, Int.max),
            (kk_char_rangeTo, 65535), (__kk_uint_rangeTo, Int(UInt32.max)), (__kk_ulong_rangeTo, -1),
        ]
        for (index, row) in rows.enumerated() {
            let (make, maximum) = row
            let last = maximum &- 1
            let valid = make(last, last)
            let overflow = make(last, maximum)
            #expect(__kk_int_range_box_or_null(valid) == (index == 0 ? valid : runtimeNullSentinelInt))
            #expect(__kk_int_range_box_or_null(overflow) == (index == 0 ? overflow : runtimeNullSentinelInt))
            var thrown = -1
            #expect(kk_range_first(valid) == last)
            #expect(kk_range_endExclusive(valid, &thrown) == maximum)
            #expect(thrown == 0)
            #expect(kk_range_endExclusive(overflow, &thrown) == runtimeExceptionCaughtSentinel)
            let error = try #require(runtimeThrowableBox(from: thrown))
            #expect(error is RuntimeIllegalStateExceptionBox)
            #expect(error.message == "Cannot return the exclusive upper bound of a range that includes MAX_VALUE.")
        }
    }

    @Test func floatingRangeNominalIdentityMatchesFactory() {
        func token(_ name: String) -> Int {
            runtimeNominalTypeToken(runtimeStableNominalTypeID(fqName: name))
        }
        let closedFloating = token("kotlin.ranges.ClosedFloatingPointRange")
        let closed = token("kotlin.ranges.ClosedRange")
        let open = token("kotlin.ranges.OpenEndRange")
        let iterable = token("kotlin.collections.Iterable")
        let f1 = Int(Float(1).bitPattern), f3 = Int(Float(3).bitPattern)
        let d1 = Int(bitPattern: UInt(Double(1).bitPattern))
        let d3 = Int(bitPattern: UInt(Double(3).bitPattern))
        let cases: [(() -> Int, [Bool])] = [
            ({ __kk_float_rangeTo(f1, f3) }, [true, true, false, false]),
            ({ __kk_float_rangeUntil(f1, f3) }, [false, false, true, false]),
            ({ __kk_double_rangeTo(d1, d3) }, [true, true, false, false]),
            ({ __kk_double_rangeUntil(d1, d3) }, [false, false, true, false]),
            ({ kk_op_rangeTo(1, 3) }, [false, true, true, true]),
            ({ kk_box_int(1) }, [false, false, false, false]),
        ]
        for (make, expected) in cases {
            let raw = make()
            let root = RuntimeGCRootedValue(raw)
            defer { withExtendedLifetime(root) {} }
            for (target, matches) in zip([closedFloating, closed, open, iterable], expected) {
                #expect(kk_op_is(raw, target) == (matches ? 1 : 0))
                #expect(kk_op_safe_cast(raw, target) == (matches ? raw : runtimeNullSentinelInt))
                var thrown = 999
                #expect(kk_op_cast(raw, target, &thrown) == (matches ? raw : 0))
                if matches {
                    #expect(thrown == 0)
                } else {
                    #expect(runtimeThrowableBox(from: thrown) is RuntimeClassCastExceptionBox)
                }
            }
        }
    }

    @Test func floatingPointEndpointProbePreservesBitsAndRejectsOtherObjects() {
        let doubleStart = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        let doubleEnd = Int(bitPattern: UInt(Double.nan.bitPattern))
        let doubleRange = __kk_double_rangeTo(doubleStart, doubleEnd)
        #expect(kk_unbox_double(__kk_floating_range_endpoint_or_null(doubleRange, 0)) == doubleStart)
        #expect(kk_unbox_double(__kk_floating_range_endpoint_or_null(doubleRange, 1)) == doubleEnd)
        let floatStart = Int(Float(-0.0).bitPattern)
        let floatEnd = Int(Float.infinity.bitPattern)
        let floatRange = __kk_float_rangeTo(floatStart, floatEnd)
        #expect(kk_unbox_float(__kk_floating_range_endpoint_or_null(floatRange, 0)) == floatStart)
        #expect(kk_unbox_float(__kk_floating_range_endpoint_or_null(floatRange, 1)) == floatEnd)
        for raw in [runtimeNullSentinelInt, 0, kk_op_rangeTo(1, 2), kk_box_double(0),
                    __kk_double_rangeUntil(0, doubleEnd), __kk_float_rangeUntil(0, floatEnd)] {
            #expect(__kk_floating_range_endpoint_or_null(raw, 0) == runtimeNullSentinelInt)
        }
    }

    @Test func floatingOpenEndpointSelectorsKeepClosedLegacyContract() {
        let doubleStart = Int(bitPattern: UInt(Double(-0.0).bitPattern))
        let doubleEnd = Int(bitPattern: UInt(Double.nan.bitPattern))
        let floatStart = Int(Float(-0.0).bitPattern)
        let floatEnd = Int(Float.infinity.bitPattern)
        let closedDouble = __kk_double_rangeTo(doubleStart, doubleEnd)
        let closedFloat = __kk_float_rangeTo(floatStart, floatEnd)
        let openDouble = __kk_double_rangeUntil(doubleStart, doubleEnd)
        let openFloat = __kk_float_rangeUntil(floatStart, floatEnd)
        let openStart = RuntimeFloatingRangeEndpointSelector.openStart.rawValue
        let openEnd = RuntimeFloatingRangeEndpointSelector.openEndExclusive.rawValue
        for selector in [Int.min, -1, 0, 1, openStart, openEnd, 4, Int.max] {
            #expect(kk_unbox_double(__kk_floating_range_endpoint_or_null(closedDouble, selector))
                == (selector == 0 ? doubleStart : doubleEnd))
            #expect(kk_unbox_float(__kk_floating_range_endpoint_or_null(closedFloat, selector))
                == (selector == 0 ? floatStart : floatEnd))
            if selector == openStart || selector == openEnd {
                #expect(kk_unbox_double(__kk_floating_range_endpoint_or_null(openDouble, selector))
                    == (selector == openStart ? doubleStart : doubleEnd))
                #expect(kk_unbox_float(__kk_floating_range_endpoint_or_null(openFloat, selector))
                    == (selector == openStart ? floatStart : floatEnd))
            } else {
                #expect(__kk_floating_range_endpoint_or_null(openDouble, selector) == runtimeNullSentinelInt)
                #expect(__kk_floating_range_endpoint_or_null(openFloat, selector) == runtimeNullSentinelInt)
            }
            for raw in [runtimeNullSentinelInt, 0, kk_op_rangeTo(1, 2), kk_box_double(0)] {
                #expect(__kk_floating_range_endpoint_or_null(raw, selector) == runtimeNullSentinelInt)
            }
        }
    }

    @Test
    func erasedIteratorDispatchPreservesNumericElementKinds() throws {
        let iteratorTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.collections.Iterator"))
        for (range, matching, mismatching) in [
            (kk_op_rangeTo(2, 2), kk_box_int(2), kk_box_long(2)),
            (__kk_uint_rangeTo(2, 2), kk_box_uint(2), kk_box_int(2)),
            (kk_long_rangeTo(2, 2), kk_box_long(2), kk_box_int(2)),
            (kk_char_rangeTo(kk_box_char(98), kk_box_char(98)), kk_box_char(98), kk_box_int(98))
        ] {
            let iterator = kk_range_iterator(range)
            let method = kk_itable_lookup_dynamic(iterator, iteratorTypeID, 1)
            try #require(method != 0)
            let next = unsafeBitCast(method, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            let element = next(iterator, &thrown)
            #expect(thrown == 0)
            #expect(kk_unbox_bool(kk_any_equals(element, 1, matching, 1)) == 1)
            #expect(kk_unbox_bool(kk_any_equals(element, 1, mismatching, 1)) == 0)
            _ = next(iterator, &thrown)
            #expect(thrown != 0)
        }
    }

    @Test
    func floatingPointRangeGettersPreserveEndpointBits() {
        let doubleEndpoints: [(start: Double, end: Double, expectedIsEmpty: Int)] = [
            (-1.25, 2.5, 0),
            (1.0, 0.0, 1),
            (-0.0, 0.0, 0),
            (-.infinity, .infinity, 0),
            (.nan, 1.0, 1),
            (0.0, .nan, 1),
        ]
        for (start, end, expectedIsEmpty) in doubleEndpoints {
            let startBits = Int(bitPattern: UInt(start.bitPattern))
            let endBits = Int(bitPattern: UInt(end.bitPattern))
            let range = __kk_double_rangeTo(startBits, endBits)
            #expect(__kk_double_range_start(range) == startBits)
            #expect(__kk_double_range_endInclusive(range) == endBits)
            #expect(__kk_double_range_isEmpty(range) == expectedIsEmpty)
        }
        let floatEndpoints: [(start: Float, end: Float, expectedIsEmpty: Int)] = [
            (-1.25, 2.5, 0),
            (1.0, 0.0, 1),
            (-0.0, 0.0, 0),
            (-.infinity, .infinity, 0),
            (.nan, 1.0, 1),
            (0.0, .nan, 1),
        ]
        for (start, end, expectedIsEmpty) in floatEndpoints {
            let startBits = Int(Int32(bitPattern: start.bitPattern))
            let endBits = Int(Int32(bitPattern: end.bitPattern))
            let range = __kk_float_rangeTo(startBits, endBits)
            #expect(__kk_float_range_start(range) == startBits)
            #expect(__kk_float_range_endInclusive(range) == endBits)
            #expect(__kk_float_range_isEmpty(range) == expectedIsEmpty)
        }
    }

    @Test(arguments: [false, true])
    func floatingRangePredicatesAgreeAcrossTypedAndNullableDispatch(exclusive: Bool) {
        // Bounds, reversals, signed zero, NaN and infinities; the NaN predicate
        // stays unordered rather than canonicalizing the carrier bits.
        let rows: [(Double, Double, Double, Int, Int, Int, Int)] = [
            (1, 2, 1, 1, 1, 0, 0), (1, 2, 2, 1, 0, 0, 0),
            (1, 2, 0, 0, 0, 0, 0), (1, 2, 3, 0, 0, 0, 0),
            (2, 1, 1, 0, 0, 1, 1), (-0.0, 0.0, -0.0, 1, 0, 0, 1),
            (.nan, 1, 0, 0, 0, 1, 1), (0, .nan, 0, 0, 0, 1, 1),
            (1, 2, .nan, 0, 0, 0, 0), (-.infinity, .infinity, .infinity, 1, 0, 0, 0),
            (-.infinity, .infinity, -.infinity, 1, 1, 0, 0),
        ]
        for (first, last, value, closedContains, openContains, closedEmpty, openEmpty) in rows {
            let d = exclusive ? __kk_double_rangeUntil(kk_double_to_bits(first), kk_double_to_bits(last))
                : __kk_double_rangeTo(kk_double_to_bits(first), kk_double_to_bits(last))
            let f = exclusive ? __kk_float_rangeUntil(kk_float_to_bits(Float(first)), kk_float_to_bits(Float(last)))
                : __kk_float_rangeTo(kk_float_to_bits(Float(first)), kk_float_to_bits(Float(last)))
            let expectedContains = exclusive ? openContains : closedContains
            let expectedEmpty = exclusive ? openEmpty : closedEmpty
            for bits in [kk_double_to_bits(value), kk_box_double_nonnull(kk_double_to_bits(value)), kk_box_float(kk_float_to_bits(Float(value)))] {
                #expect(__kk_double_range_contains(d, bits) == expectedContains)
                #expect(__kk_floating_range_contains_or_null(d, bits) == expectedContains)
            }
            for bits in [kk_float_to_bits(Float(value)), kk_box_float(kk_float_to_bits(Float(value))), kk_box_double_nonnull(kk_double_to_bits(value))] {
                #expect(__kk_float_range_contains(f, bits) == expectedContains)
                #expect(__kk_floating_range_contains_or_null(f, bits) == expectedContains)
            }
            #expect(__kk_double_range_isEmpty(d) == expectedEmpty)
            #expect(__kk_float_range_isEmpty(f) == expectedEmpty)
            #expect(__kk_floating_range_isEmpty_or_null(d) == expectedEmpty)
            #expect(__kk_floating_range_isEmpty_or_null(f) == expectedEmpty)
        }
    }

    @Test func floatingRangeNullableProbesRequireCurrentTypedMembership() {
        let double = RuntimeDoubleRangeBox(first: 1, last: 2)
        let float = RuntimeFloatRangeBox(first: 1, last: 2)
        let doubleRaw = registerRuntimeObject(double)
        let floatRaw = registerRuntimeObject(float)
        #expect(__kk_floating_range_isEmpty_or_null(doubleRaw) == 0)
        #expect(__kk_floating_range_isEmpty_or_null(floatRaw) == 0)
        _ = runtimeReleaseObject(doubleRaw)
        _ = runtimeReleaseObject(floatRaw)
        for raw in [doubleRaw, floatRaw, 0, runtimeNullSentinelInt, kk_op_rangeTo(1, 2), kk_box_double(0)] {
            #expect(__kk_floating_range_contains_or_null(raw, 0) == runtimeNullSentinelInt)
            #expect(__kk_floating_range_isEmpty_or_null(raw) == runtimeNullSentinelInt)
        }
        withExtendedLifetime((double, float)) {}
    }

    @Test
    func rangesCompareByValueAndEmptyRangesCompareEqual() {
        let range = kk_op_rangeTo(1, 3)
        let sameRange = kk_op_rangeTo(1, 3)
        let differentRange = kk_op_rangeTo(1, 4)
        let emptyRange = kk_op_rangeTo(5, 2)
        let otherEmptyRange = kk_op_rangeTo(10, 0)
        let progression = __kk_op_step(range, 3, nil)
        let sameProgression = __kk_op_step(sameRange, 3, nil)
        let longUntil = __kk_long_rangeUntil(4_294_967_297, 4_294_967_300)
        let sameLongUntil = __kk_long_rangeUntil(4_294_967_297, 4_294_967_300)
        let charUntil = __kk_char_rangeUntil(kk_box_char(97), kk_box_char(99))
        let sameCharUntil = __kk_char_rangeUntil(kk_box_char(97), kk_box_char(99))

        #expect(runtimeValuesEqual(range, sameRange))
        #expect(!runtimeValuesEqual(range, differentRange))
        #expect(runtimeValuesEqual(emptyRange, otherEmptyRange))
        #expect(runtimeValuesEqual(progression, sameProgression))
        #expect(runtimeValuesEqual(longUntil, sameLongUntil))
        #expect(runtimeValuesEqual(charUntil, sameCharUntil))
        #expect(kk_structural_eq(range, sameRange) == 1)
        #expect(kk_structural_ne(range, differentRange) == 1)
    }

    @Test
    func rangesUseKotlinHashContracts() {
        let intRange = kk_op_rangeTo(1, 3)
        let emptyRange = kk_op_rangeTo(5, 2)
        let progression = __kk_op_step(kk_op_rangeTo(1, 10), 3, nil)
        let longRange = kk_long_rangeTo(1, 3)
        let longProgression = __kk_op_step(longRange, 3, nil)
        let charRange = kk_char_rangeTo(kk_box_char(97), kk_box_char(99))
        let charProgression = __kk_char_range_step(charRange, 2, nil)

        #expect(kk_any_hashCode(intRange, 1) == 34)
        #expect(kk_any_hashCode(emptyRange, 1) == -1)
        #expect(kk_any_hashCode(progression, 1) == 1274)
        #expect(kk_any_hashCode(longRange, 1) == 34)
        #expect(kk_any_hashCode(longProgression, 1) == 995)
        #expect(kk_any_hashCode(charRange, 1) == 3106)
        #expect(kk_any_hashCode(charProgression, 1) == 96_288)
    }

    @Test
    func charRangesAndProgressionsRenderCharactersAfterTypeErasure() throws {
        let rangeRaw = kk_char_rangeTo(kk_box_char(97), kk_box_char(103))
        let range = try #require(runtimeRangeBox(from: rangeRaw))
        let ascendingRaw = __kk_char_range_step(rangeRaw, 3, nil)
        let ascending = try #require(runtimeRangeBox(from: ascendingRaw))
        let descending = RuntimeRangeBox(first: 104, last: 98, step: -3, kind: .charProgression)

        #expect(runtimeRangeToString(range) == "a..g")
        #expect(runtimeRangeToString(ascending) == "a..g step 3")
        #expect(runtimeRangeToString(descending) == "h downTo b step 3")
        #expect(runtimeRangeToString(RuntimeRangeBox(first: 0x03B1, last: 0x03B3, step: 1, kind: .charRange)) == "α..γ")
        #expect(runtimeRangeToString(RuntimeRangeBox(first: 1, last: 3, step: 1, kind: .intRange)) == "1..3")
        #expect(extractString(from: kk_any_to_string(kk_any_equals(rangeRaw, 1, ascendingRaw, 1), 2)) == "false")
    }

    @Test
    func charRangeStringConversionUsesCharactersThroughErasedDispatch() {
        let range = kk_char_rangeTo(kk_box_char(97), kk_box_char(122))
        let ascending = __kk_char_range_step(range, 2, nil)
        let descending = __kk_char_progression_fromClosedRange(0, kk_box_char(122), kk_box_char(97), -3, nil)
        let unitStep = __kk_char_range_step(range, 1, nil)
        let empty = kk_char_rangeTo(kk_box_char(122), kk_box_char(97))
        let unicode = kk_char_rangeTo(kk_box_char(0x03B1), kk_box_char(0x03B3))
        let nul = kk_char_rangeTo(kk_box_char(0), kk_box_char(0))

        for (raw, expected) in [
            (range, "a..z"),
            (ascending, "a..y step 2"),
            (descending, "z downTo b step 3"),
            (unitStep, "a..z step 1"),
            (empty, "z..a"),
            (unicode, "α..γ"),
            (nul, "\u{0000}..\u{0000}"),
        ] {
            #expect(extractString(from: kk_any_to_string(raw, 0)) == expected)
            #expect(extractString(from: kk_any_to_string_nullable(raw, 0)) == expected)
            #expect(runtimeElementToString(raw) == expected)
            #expect(runtimeRenderAnyForPrint(raw) == expected)
        }
    }

    @Test
    func erasedNumericRangesAndProgressionsKeepTypedEndpointRendering() {
        let cases: [(RuntimeRangeBox, String)] = [
            (RuntimeRangeBox(first: -2, last: 2, step: 1, kind: .intRange), "-2..2"),
            (RuntimeRangeBox(first: 5, last: 1, step: -2, kind: .intProgression), "5 downTo 1 step 2"),
            (RuntimeRangeBox(first: 4_294_967_297, last: 4_294_967_299, step: 1, kind: .longRange), "4294967297..4294967299"),
            (RuntimeRangeBox(first: -5, last: 1, step: 3, kind: .longProgression), "-5..1 step 3"),
            (RuntimeRangeBox(first: 4_294_967_294, last: 4_294_967_295, step: 1, kind: .uintRange), "4294967294..4294967295"),
            (RuntimeRangeBox(first: 4_294_967_295, last: 4_294_967_293, step: -2, kind: .uintProgression), "4294967295 downTo 4294967293 step 2"),
            (RuntimeRangeBox(first: -3, last: -1, step: 1, kind: .ulongRange), "18446744073709551613..18446744073709551615"),
            (RuntimeRangeBox(first: -1, last: -3, step: -2, kind: .ulongProgression), "18446744073709551615 downTo 18446744073709551613 step 2"),
            (RuntimeRangeBox(first: 5, last: 2, step: 1, kind: .intRange), "5..2"),
        ]
        for (box, expected) in cases {
            let raw = registerRuntimeObject(box)
            #expect(runtimeElementToString(raw) == expected)
            #expect(runtimeRenderAnyForPrint(raw) == expected)
        }

        // Floating ranges use separate receiver types and retain their own renderers.
        let doubleStart = Int(bitPattern: UInt(Double(1.25).bitPattern))
        let doubleEnd = Int(bitPattern: UInt(Double(2.5).bitPattern))
        let floatStart = Int(Float(1.25).bitPattern)
        let floatEnd = Int(Float(2.5).bitPattern)
        func expectRendering(_ raw: Int, _ expected: String) {
            #expect(runtimeElementToString(raw) == expected)
            #expect(runtimeRenderAnyForPrint(raw) == expected)
        }
        expectRendering(__kk_double_rangeTo(doubleStart, doubleEnd), "1.25..2.5")
        expectRendering(__kk_double_rangeUntil(doubleStart, doubleEnd), "1.25..<2.5")
        expectRendering(__kk_float_rangeTo(floatStart, floatEnd), "1.25..2.5")
        expectRendering(__kk_float_rangeUntil(floatStart, floatEnd), "1.25..<2.5")
    }

    @Test
    func erasedCharEqualityPreservesRangeOverrides() {
        let range = kk_char_rangeTo(kk_box_char(97), kk_box_char(99))
        let progression = __kk_char_range_step(range, 1, nil)
        #expect(kk_unbox_bool(kk_any_equals(progression, 1, range, 1)) == 1)
        #expect(kk_unbox_bool(kk_any_equals(range, 1, progression, 1)) == 0)
        #expect(kk_unbox_bool(kk_any_equals(progression, 1, kk_box_int_static(range), 0)) == 1)
    }

    @Test
    func nominalRangeKindsRemainDistinctInCollections() {
        let intRange = kk_op_rangeTo(1, 3)
        let sameIntRange = kk_op_rangeTo(1, 3)
        let longRange = kk_long_rangeTo(1, 3)
        let list = RuntimeListBox(elements: [intRange])
        let map = RuntimeMapBox(keys: [intRange], values: [42])

        #expect(list.elements.contains { runtimeValuesEqual($0, sameIntRange) })
        #expect(map.index(ofRawKey: sameIntRange) == 0)
        #expect(!runtimeValuesEqual(intRange, longRange))
        #expect(kk_unbox_bool(kk_any_equals(intRange, 1, sameIntRange, 1)) == 1)
        #expect(kk_unbox_bool(kk_any_equals(intRange, 1, longRange, 1)) == 0)
    }
}
