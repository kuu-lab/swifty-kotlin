@testable import Runtime
import Testing

/// STDLIB-022: Comprehensive edge-case coverage for IntRange, LongRange, CharRange,
/// UIntRange, ULongRange, their progressions (step / downTo / until / rangeUntil),
/// and ClosedRange / OpenEndRange contracts.
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeRangeProgressionEdgeCaseTests {
    // MARK: - Empty range (from > to)

    @Test func intEmptyRange_isEmpty() {
        let empty = kk_op_rangeTo(10, 1)
        #expect(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: empty)!), "from > to must be empty")
    }

    @Test func intEmptyRange_containsFalse() {
        let empty = kk_op_rangeTo(10, 1)
        #expect(kk_range_contains(empty, 5) == 0, "empty range must not contain anything")
    }

    @Test func intEmptyRange_countIsZero() {
        let empty = kk_op_rangeTo(10, 1)
        #expect(kk_range_count(empty) == 0)
    }

    @Test func intEmptyRange_toListIsEmpty() {
        let empty = kk_op_rangeTo(10, 1)
        let list = kk_range_toList(empty)
        #expect(kk_list_size(list) == 0)
    }

    // MARK: - Single-element range (from == to)

    @Test func intSingleElementRange_notEmpty() {
        let single = kk_op_rangeTo(7, 7)
        #expect(!(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: single)!)))
        #expect(kk_range_count(single) == 1)
    }

    @Test func intSingleElementRange_contains() {
        let single = kk_op_rangeTo(7, 7)
        #expect(kk_range_contains(single, 7) == 1)
        #expect(kk_range_contains(single, 6) == 0)
        #expect(kk_range_contains(single, 8) == 0)
    }

    @Test func intSingleElementRange_toList() {
        let single = kk_op_rangeTo(7, 7)
        let list = kk_range_toList(single)
        #expect(kk_list_size(list) == 1)
        #expect(kk_list_get(list, 0) == 7)
    }

    // MARK: - Boundary values (Int.MIN / Int.MAX)

    @Test func intBoundaryRange_minToMin() {
        let range = kk_op_rangeTo(Int.min, Int.min)
        #expect(kk_range_count(range) == 1)
        #expect(kk_range_contains(range, registerRuntimeObject(RuntimeIntBox(Int.min))) == 1)
    }

    @Test func intBoundaryRange_maxToMax() {
        let range = kk_op_rangeTo(Int.max, Int.max)
        #expect(kk_range_count(range) == 1)
        #expect(kk_range_contains(range, Int.max) == 1)
    }

    @Test func intBoundaryRange_minToMaxContainsBothEnds() {
        let range = kk_op_rangeTo(Int.min, Int.max)
        #expect(kk_range_contains(range, Int.min) == 1)
        #expect(kk_range_contains(range, Int.max) == 1)
        #expect(kk_range_contains(range, 0) == 1)
    }

    @Test func intBoundaryRange_downToMaxMinDoesNotTrap() {
        // (Int.max downTo Int.min) — must not crash
        let range = __kk_op_downTo(Int.max, Int.min)
        _ = kk_range_first(range)
        _ = kk_range_last(range)
    }

    @Test func containsAcrossSignedAndUnsignedBitBoundaries() {
        // Direct boxes exercise the helper's full-width storage contract,
        // including zero/Int.min steps rejected by public constructors.
        let cases: [(RuntimeRangeKind, Int, Int, Int, Int, Int)] = [
            (.longProgression, Int.min, Int.max, 2, Int.min, 1),
            (.longProgression, Int.min, Int.max, 2, Int.max, 0),
            (.longProgression, Int.min, Int.max, 2, 0, 1),
            (.longProgression, Int.max, Int.min, -2, Int.min, 0),
            (.longProgression, Int.max, Int.min, -2, -1, 1),
            (.longProgression, 0, Int.min, Int.min, Int.min, 1),
            (.longProgression, 0, Int.min, Int.min, -1, 0),
            (.ulongProgression, Int.max, Int.min + 3, 2, Int.min + 1, 1),
            (.ulongProgression, Int.max, Int.min + 3, 2, Int.min, 0),
            (.ulongProgression, -1, 0, Int.min, Int.max, 1),
            (.ulongProgression, -1, 0, Int.min, 0, 0),
            (.ulongRange, -1, 0, 1, -1, 0),
            (.longRange, 1, 1, 0, 1, 0),
            (.ulongRange, 1, 1, 0, 1, 0),
        ]
        for (kind, first, last, step, element, expected) in cases {
            let range = RuntimeRangeBox(first: first, last: last, step: step, kind: kind)
            let boxed = registerRuntimeObject(RuntimeIntBox(element))
            #expect(runtimeRangeContains(range, boxed) == expected)
        }

        let signed = __kk_op_step(kk_op_rangeTo(1, 7), 2, nil)
        #expect(kk_range_contains(signed, kk_box_int(1)) == 1)
        #expect(kk_range_contains(signed, kk_box_int(6)) == 0)
        let unsigned = __kk_ulong_step(__kk_ulong_downTo(10, 1), 3)
        #expect(kk_range_contains(unsigned, kk_box_ulong(7)) == 1)
        #expect(kk_range_contains(unsigned, kk_box_ulong(8)) == 0)
    }

    // MARK: - Step > 1 (IntProgression)

    @Test func intProgressionStepTwo() {
        let range = __kk_op_step(kk_op_rangeTo(1, 10), 2, nil)
        // 1,3,5,7,9 — last aligned to 9
        #expect(kk_range_first(range) == 1)
        #expect(kk_range_last(range) == 9)
        #expect(kk_range_count(range) == 5)
        let list = kk_range_toList(range)
        #expect(kk_list_size(list) == 5)
        #expect(kk_list_get(list, 0) == 1)
        #expect(kk_list_get(list, 4) == 9)
    }

    @Test func intProgressionStepExactlyFitsRange() {
        // (0..6) step 2 -> 0,2,4,6; last == 6 (exact fit)
        let range = __kk_op_step(kk_op_rangeTo(0, 6), 2, nil)
        #expect(kk_range_last(range) == 6)
        #expect(kk_range_count(range) == 4)
    }

    @Test func intProgressionStepLargerThanRange() {
        // (1..3) step 10 -> [1]; last == 1
        let range = __kk_op_step(kk_op_rangeTo(1, 3), 10, nil)
        #expect(kk_range_count(range) == 1)
        let list = kk_range_toList(range)
        #expect(kk_list_size(list) == 1)
        #expect(kk_list_get(list, 0) == 1)
    }

    @Test func intProgressionStep_lastAdjustedCorrectly() {
        // Kotlin rule: last = first + ((end - first) / step) * step
        // (2..11) step 3 -> 2,5,8,11; last == 11
        let range = __kk_op_step(kk_op_rangeTo(2, 11), 3, nil)
        #expect(kk_range_last(range) == 11)
        #expect(kk_range_count(range) == 4)
    }

    @Test func intProgressionStep_lastRoundedDown() {
        // (2..10) step 3 -> 2,5,8; last adjusted to 8, not 10
        let range = __kk_op_step(kk_op_rangeTo(2, 10), 3, nil)
        #expect(kk_range_last(range) == 8)
        #expect(kk_range_count(range) == 3)
    }

    // MARK: - Negative step via downTo

    @Test func downToBasic() {
        let range = __kk_op_downTo(5, 1)
        #expect(kk_range_first(range) == 5)
        #expect(kk_range_last(range) == 1)
        #expect(kk_range_count(range) == 5)
    }

    @Test func downTo_iterationOrder() {
        let range = __kk_op_downTo(5, 1)
        let list = kk_range_toList(range)
        #expect(kk_list_size(list) == 5)
        #expect(kk_list_get(list, 0) == 5)
        #expect(kk_list_get(list, 4) == 1)
    }

    @Test func downToStep_containsOnlyReachableElements() {
        // (10 downTo 1 step 3) -> 10,7,4,1
        let range = __kk_op_step(__kk_op_downTo(10, 1), 3, nil)
        #expect(kk_range_contains(range, 10) == 1)
        #expect(kk_range_contains(range, 7) == 1)
        #expect(kk_range_contains(range, 4) == 1)
        #expect(kk_range_contains(range, 1) == 1)
        #expect(kk_range_contains(range, 9) == 0, "9 is not reachable from 10 with step 3")
        #expect(kk_range_contains(range, 3) == 0)
    }

    @Test func downTo_isEmpty_whenFromLtTo() {
        // downTo with from < to is empty (negative step, first < last)
        let empty = __kk_op_downTo(1, 5)
        #expect(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: empty)!))
        #expect(kk_range_count(empty) == 0)
    }

    // MARK: - until / rangeUntil (open-end)

    @Test func untilExcludesEndpoint() {
        // (1 until 5) should contain 1..4, not 5
        let range = __kk_op_rangeUntil(1, 5)
        #expect(kk_range_contains(range, 4) == 1)
        #expect(kk_range_contains(range, 5) == 0, "until must exclude endpoint")
    }

    @Test func untilCount() {
        // (1 until 5) -> [1,2,3,4]; count = 4
        let range = __kk_op_rangeUntil(1, 5)
        #expect(kk_range_count(range) == 4)
    }

    @Test func untilSameEndpoints_isEmpty() {
        // (5 until 5) is empty
        let range = __kk_op_rangeUntil(5, 5)
        #expect(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: range)!))
        #expect(kk_range_count(range) == 0)
    }

    @Test func untilEndLessThanStart_isEmpty() {
        // (5 until 3) is empty
        let range = __kk_op_rangeUntil(5, 3)
        #expect(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: range)!))
    }

    @Test func untilToList() {
        let range = __kk_op_rangeUntil(1, 5)
        let list = kk_range_toList(range)
        #expect(kk_list_size(list) == 4)
        #expect(kk_list_get(list, 0) == 1)
        #expect(kk_list_get(list, 3) == 4)
    }

    @Test func untilWithStep() {
        // (1 until 10 step 3) -> 1,4,7; last aligned to 7
        let range = __kk_op_step(__kk_op_rangeUntil(1, 10), 3, nil)
        #expect(kk_range_count(range) == 3)
        let list = kk_range_toList(range)
        #expect(kk_list_get(list, 0) == 1)
        #expect(kk_list_get(list, 2) == 7)
    }

    // MARK: - reversed()

    @Test func reversedOfDescendingRange() {
        let range = __kk_op_downTo(5, 1)
        let rev = kk_range_reversed(range)
        #expect(kk_range_first(rev) == 1)
        #expect(kk_range_last(rev) == 5)
        let list = kk_range_toList(rev)
        #expect(kk_list_get(list, 0) == 1)
        #expect(kk_list_get(list, 4) == 5)
    }

    @Test func reversedOfEmptyRange_staysEmpty() {
        let empty = kk_op_rangeTo(10, 1)
        let rev = kk_range_reversed(empty)
        #expect(kk_range_count(rev) == 0)
    }

    @Test func allProgressionConstructorsKeepValidationAndAlignment() throws {
        typealias Constructor = (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
        let cases: [(Constructor, RuntimeRangeKind, Int, String)] = [
            (__kk_int_progression_fromClosedRange, .intProgression, Int(Int32.min), "Int"),
            (__kk_long_progression_fromClosedRange, .longProgression, Int.min, "Long"),
            (__kk_uint_progression_fromClosedRange, .uintProgression, Int(Int32.min), "Int"),
            (__kk_ulong_progression_fromClosedRange, .ulongProgression, Int.min, "Long"),
            (__kk_char_progression_fromClosedRange, .charProgression, Int(Int32.min), "Int"),
        ]
        for (construct, kind, minimum, typeName) in cases {
            let start = kind == .charProgression ? kk_box_char(65) : 65
            let end = kind == .charProgression ? kk_box_char(72) : 72
            var thrown = 123
            let forward = try #require(runtimeRangeBox(from: construct(0, start, end, 3, &thrown)))
            #expect(thrown == 0)
            #expect(forward.kind == kind)
            #expect(forward.first == 65)
            #expect(forward.last == 71)
            #expect(forward.step == 3)
            let reverse = try #require(runtimeRangeBox(from: construct(0, end, start, -3, nil)))
            #expect(reverse.kind == kind)
            #expect(reverse.first == 72)
            #expect(reverse.last == 66)
            #expect(reverse.step == -3)

            for (badStep, message) in [
                (0, "Step must be non-zero."),
                (minimum, "Step must be greater than \(typeName).MIN_VALUE to avoid overflow on negation."),
            ] {
                thrown = 123
                #expect(construct(0, start, end, badStep, &thrown) == 0)
                #expect(thrown != 0 && thrown != 123)
                #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == message)
                #expect(construct(0, start, end, badStep, nil) == 0)
            }
        }

        let signed = try #require(runtimeRangeBox(from: __kk_long_progression_fromClosedRange(0, Int.min, Int.max, 2, nil)))
        #expect(signed.first == Int.min)
        #expect(signed.last == Int.max - 1)
        let unsigned = try #require(runtimeRangeBox(from: __kk_ulong_progression_fromClosedRange(0, Int.max, Int.min + 3, 2, nil)))
        #expect(unsigned.first == Int.max)
        #expect(unsigned.last == Int.min + 3)
    }

    // MARK: - IntProgression fromClosedRange

    @Test func intProgressionFromClosedRange_positiveStep() {
        // (1..10 step 3) -> first=1, last=10, count=4
        let p = __kk_int_progression_fromClosedRange(0, 1, 10, 3, nil)
        #expect(kk_range_first(p) == 1)
        #expect(kk_range_last(p) == 10)
        #expect(kk_range_count(p) == 4)
    }

    @Test func intProgressionFromClosedRange_negativeStep_downTo() {
        // (10..1 step -3) -> first=10, last=1, count=4
        let p = __kk_int_progression_fromClosedRange(0, 10, 1, -3, nil)
        #expect(kk_range_first(p) == 10)
        #expect(kk_range_last(p) == 1)
        #expect(kk_range_count(p) == 4)
    }

    @Test func intProgressionFromClosedRange_stepZeroThrows() {
        var thrown = 0
        _ = __kk_int_progression_fromClosedRange(0, 1, 10, 0, &thrown)
        #expect(thrown != 0, "step=0 must throw IllegalArgumentException")
    }

    @Test func intProgressionFromClosedRange_stepIntMinThrows() {
        var thrown = 0
        _ = __kk_int_progression_fromClosedRange(0, 1, 10, Int(Int32.min), &thrown)
        #expect(thrown != 0, "step=Int.MIN_VALUE (Int32) must throw")
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Step must be greater than Int.MIN_VALUE to avoid overflow on negation.")
    }

    // MARK: - until: empty ranges keep step 1; minimum bound yields EMPTY

    @Test func intUntil_emptyKeepsStepOne() {
        let r = runtimeRangeBox(from: __kk_op_rangeUntil(5, 3))!
        #expect(r.first == 5 && r.last == 2 && r.step == 1)
        #expect(runtimeRangeIsEmpty(r))
    }

    @Test func untilAtMinimumBoundIsCanonicalEmpty() {
        let i = runtimeRangeBox(from: __kk_op_rangeUntil(7, Int(Int32.min)))!
        #expect(i.first == 1 && i.last == 0 && runtimeRangeIsEmpty(i))
        let l = runtimeRangeBox(from: __kk_long_rangeUntil(7, Int.min))!
        #expect(l.first == 1 && l.last == 0)
        let u = runtimeRangeBox(from: __kk_uint_rangeUntil(7, 0))!
        #expect(u.first == Int(UInt32.max) && u.last == 0 && runtimeRangeIsEmpty(u))
    }

    @Test func progressionEqualsAcceptsRangeButNotViceVersa() {
        let range = runtimeRangeBox(from: kk_op_rangeTo(1, 3))!
        let prog = runtimeRangeBox(from: __kk_op_step(kk_op_rangeTo(1, 3), 1, nil))!
        #expect(runtimeRangesEqual(prog, range))
        #expect(!runtimeRangesEqual(range, prog))
    }

    // MARK: - LongRange edge cases

    @Test func longRange_emptyWhenFromGtTo() {
        let empty = kk_long_rangeTo(100, 1)
        #expect(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: empty)!))
    }

    @Test func longRange_singleElement() {
        let r = kk_long_rangeTo(42, 42)
        #expect(!(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: r)!)))
        #expect(kk_range_contains(r, 42) == 1)
        #expect(kk_range_contains(r, 41) == 0)
    }

    @Test func longRange_containsBothEnds() {
        let r = kk_long_rangeTo(1, 10)
        #expect(kk_range_contains(r, 1) == 1)
        #expect(kk_range_contains(r, 10) == 1)
        #expect(kk_range_contains(r, 0) == 0)
        #expect(kk_range_contains(r, 11) == 0)
    }

    @Test func longRange_step2ContainsOnlyEvenFromFirst() {
        // (1..10 step 2) -> 1,3,5,7,9; step-reachable from 1
        let p = __kk_long_progression_fromClosedRange(0, 1, 10, 2, nil)
        #expect(kk_range_contains(p, 1) == 1)
        #expect(kk_range_contains(p, 3) == 1)
        #expect(kk_range_contains(p, 9) == 1)
        #expect(kk_range_contains(p, 2) == 0)
        #expect(kk_range_contains(p, 10) == 0, "10 is not reachable from 1 with step 2")
    }

    @Test func longRange_reversed() {
        let r = kk_long_rangeTo(1, 5)
        let rev = kk_range_reversed(r)
        #expect(kk_range_first(rev) == 5)
        #expect(kk_range_last(rev) == 1)
    }

    @Test func longProgressionFromClosedRange_negativeStep() {
        // Exercise the signed descending helper path.
        let progression = __kk_long_progression_fromClosedRange(0, 10, 1, -3, nil)
        #expect(kk_range_first(progression) == 10)
        #expect(kk_range_last(progression) == 1)
        #expect(kk_range_count(progression) == 4)
        let list = kk_long_range_toList(progression)
        #expect(kk_list_size(list) == 4)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == 10)
        #expect(kk_unbox_long(kk_list_get(list, 3)) == 1)
    }

    @Test func longProgression_stepZeroThrows() {
        var thrown = 0
        _ = __kk_long_progression_fromClosedRange(0, 1, 10, 0, &thrown)
        #expect(thrown != 0, "step=0 must throw for LongProgression")
    }

    @Test func longProgressionFromClosedRange_stepLongMinThrows() {
        var thrown = 0
        _ = __kk_long_progression_fromClosedRange(0, 1, 10, Int.min, &thrown)
        #expect(thrown != 0, "step=Long.MIN_VALUE must throw for LongProgression")
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Step must be greater than Long.MIN_VALUE to avoid overflow on negation.")
    }

    // MARK: - CharProgression fromClosedRange

    @Test func charProgressionFromClosedRange_positiveStep() {
        let a = kk_box_char(Int(Unicode.Scalar("a").value))
        let g = kk_box_char(Int(Unicode.Scalar("g").value))
        let progression = __kk_char_progression_fromClosedRange(0, a, g, 2, nil)
        let list = kk_char_range_toList(progression)

        #expect(kk_list_size(list) == 4)
        #expect(kk_unbox_char(kk_range_first(progression)) == Int(Unicode.Scalar("a").value))
        #expect(kk_unbox_char(kk_range_last(progression)) == Int(Unicode.Scalar("g").value))
        #expect(kk_range_step(progression) == 2)
    }

    @Test func charProgressionFromClosedRange_negativeStep() {
        let g = kk_box_char(Int(Unicode.Scalar("g").value))
        let a = kk_box_char(Int(Unicode.Scalar("a").value))
        let progression = __kk_char_progression_fromClosedRange(0, g, a, -2, nil)
        let list = kk_char_range_toList(progression)

        #expect(kk_list_size(list) == 4)
        #expect(kk_unbox_char(kk_range_first(progression)) == Int(Unicode.Scalar("g").value))
        #expect(kk_unbox_char(kk_range_last(progression)) == Int(Unicode.Scalar("a").value))
        #expect(kk_range_step(progression) == -2)
    }

    @Test func charProgressionFromClosedRange_stepZeroThrows() {
        let a = kk_box_char(Int(Unicode.Scalar("a").value))
        let g = kk_box_char(Int(Unicode.Scalar("g").value))
        var thrown = 0
        _ = __kk_char_progression_fromClosedRange(0, a, g, 0, &thrown)
        #expect(thrown != 0, "step=0 must throw for CharProgression")
    }

    @Test func charProgressionStepRealignsLast() {
        let a = kk_box_char(Int(Unicode.Scalar("a").value))
        let h = kk_box_char(Int(Unicode.Scalar("h").value))
        let progression = __kk_char_progression_fromClosedRange(0, a, h, 1, nil)
        let stepped = __kk_char_range_step(progression, 3, nil)

        #expect(kk_unbox_char(kk_range_last(stepped)) == Int(Unicode.Scalar("g").value))
        #expect(kk_list_size(kk_char_range_toList(stepped)) == 3)
        #expect(!(RuntimeSignedRangeHOFKind.isEmpty(runtimeRangeBox(from: stepped)!)))
    }

    @Test func charProgressionGenericIteratorPreservesCharIdentity() {
        let eScalar = Int(Unicode.Scalar("e").value)
        let aScalar = Int(Unicode.Scalar("a").value)
        let progression = __kk_char_progression_fromClosedRange(
            0,
            kk_box_char(eScalar),
            kk_box_char(aScalar),
            -1,
            nil
        )

        let genericIterator = kk_range_iterator(progression, nil)
        let genericElement = kk_iterator_next(genericIterator, nil)
        #expect(kk_unbox_char(genericElement) == eScalar)
        #expect(runtimeElementToString(genericElement) == "e")

        let primitiveIterator = kk_range_iterator(progression, nil)
        #expect(kk_range_next(primitiveIterator) == eScalar)
    }

    // MARK: - CharRange edge cases

    @Test func charRangeListOperationsPreserveVisitOrderAndBoxedValues() {
        let cases: [(first: Int, last: Int, step: Int, expected: [Int])] = [
            (97, 103, 2, [97, 99, 101, 103]),
            (103, 97, -2, [103, 101, 99, 97]),
            (97, 106, 4, [97, 101, 105]),
            (106, 97, -4, [106, 102, 98]),
            (97, 103, 0, []),
            (103, 97, 1, []),
            (97, 103, -1, []),
            (99, 99, Int.max, [99]),
            (0xD7FF, 0xD801, 1, [0xD7FF, 0xD800, 0xD801]),
        ]
        func values(_ list: Int) -> [Int] {
            (0 ..< kk_list_size(list)).map { kk_unbox_char(kk_list_get(list, $0)) }
        }
        for test in cases {
            // Registered boxes also cover the legacy unaligned and zero-step
            // cases without asking a public constructor to normalize them.
            let range = registerRuntimeObject(RuntimeRangeBox(
                first: kk_box_char(test.first), last: kk_box_char(test.last),
                step: test.step, kind: .charProgression
            ))
            #expect(values(kk_char_range_toList(range)) == test.expected)
            #expect(values(kk_char_range_sorted(range)) == test.expected.sorted())
            for count in [0, 1, 2, 10] {
                var thrown = 0
                let dropped = kk_char_range_drop(range, count, &thrown)
                #expect(thrown == 0)
                #expect(values(dropped) == Array(test.expected.dropFirst(count)))
            }
            var thrown = 0
            #expect(values(kk_char_range_drop(range, -1, &thrown)).isEmpty)
            #expect(thrown != 0)
        }
        #expect(values(kk_char_range_toList(0)).isEmpty)
    }

    @Test func charRange_toListAscending() {
        // ('a'..'e') -> ['a','b','c','d','e']
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let eBoxed = kk_box_char(Int(Unicode.Scalar("e").value))
        let range = kk_op_rangeTo(aBoxed, eBoxed)
        let list = kk_char_range_toList(range)
        #expect(kk_list_size(list) == 5)
    }

    @Test func charRange_emptyWhenFromGtTo() {
        // ('z'..'a') -> empty
        let zBoxed = kk_box_char(Int(Unicode.Scalar("z").value))
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let range = kk_op_rangeTo(zBoxed, aBoxed)
        let list = kk_char_range_toList(range)
        #expect(kk_list_size(list) == 0, "CharRange from > to must produce empty list")
    }

    @Test func charRange_singleElement() {
        let cBoxed = kk_box_char(Int(Unicode.Scalar("c").value))
        let range = kk_op_rangeTo(cBoxed, cBoxed)
        let list = kk_char_range_toList(range)
        #expect(kk_list_size(list) == 1)
    }

    @Test func charRange_take() {
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let zBoxed = kk_box_char(Int(Unicode.Scalar("z").value))
        let range = kk_op_rangeTo(aBoxed, zBoxed)
        let taken = kk_char_range_take(range, 3, nil)
        #expect(kk_list_size(taken) == 3)
    }

    @Test func charRange_drop() {
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let eBoxed = kk_box_char(Int(Unicode.Scalar("e").value))
        let range = kk_op_rangeTo(aBoxed, eBoxed)
        // ('a'..'e') drop 2 -> ['c','d','e']
        let dropped = kk_char_range_drop(range, 2, nil)
        #expect(kk_list_size(dropped) == 3)
    }

    @Test func charRange_takeNegativeCountThrows() {
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let zBoxed = kk_box_char(Int(Unicode.Scalar("z").value))
        let range = kk_op_rangeTo(aBoxed, zBoxed)
        var thrown: Int = 0
        let taken = kk_char_range_take(range, -1, &thrown)
        #expect(kk_list_size(taken) == 0)
        #expect(thrown != 0)
    }

    @Test func charRange_dropNegativeCountThrows() {
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        let eBoxed = kk_box_char(Int(Unicode.Scalar("e").value))
        let range = kk_op_rangeTo(aBoxed, eBoxed)
        var thrown: Int = 0
        let dropped = kk_char_range_drop(range, -1, &thrown)
        #expect(kk_list_size(dropped) == 0)
        #expect(thrown != 0)
    }

    @Test func charRange_sorted_descendingInput() {
        // Sorted should still return ascending order
        let eBoxed = kk_box_char(Int(Unicode.Scalar("e").value))
        let aBoxed = kk_box_char(Int(Unicode.Scalar("a").value))
        // Descending range with step -1
        let range = __kk_op_downTo(eBoxed, aBoxed)
        let sorted = kk_char_range_sorted(range)
        #expect(kk_list_size(sorted) == 5)
        // first element should be 'a' (smallest)
        let firstChar = kk_unbox_char(kk_list_get(sorted, 0))
        let lastChar = kk_unbox_char(kk_list_get(sorted, 4))
        #expect(firstChar == Int(Unicode.Scalar("a").value))
        #expect(lastChar == Int(Unicode.Scalar("e").value))
    }

    // MARK: - UIntRange edge cases
    //
    // KSP-1523: contains/isEmpty/first/last/firstOrNull/lastOrNull/count/sum/
    // reversed/sorted/toList moved to bundled Kotlin source (RangeHOF.kt);
    // average/toUIntArray were removed outright instead — neither is a real
    // UIntRange member in Kotlin (confirmed via diff_kotlinc.sh: kotlinc
    // rejects both on a UIntRange receiver). Either way their kk_uint_range_*
    // Runtime bridges were deleted — the edge cases those tests covered
    // (empty range, single element, downTo + step alignment, reversed,
    // values near UInt.MAX_VALUE) are now exercised at the compiler level
    // via Tests/SharedFixtures/Kotlin/uint_range.kt and the kklib-mode self-contained
    // check, per stdlib-pipeline.md §13-4's dual-oracle requirement — not by
    // calling the removed bridges directly.

    @Test func uIntRange_step2_lastAligned() {
        // (1u..10u step 2) -> 1,3,5,7,9; last aligned to 9
        let p = __kk_uint_step(__kk_uint_rangeTo(1, 10), 2)
        #expect(kk_range_first(p) == 1)
        #expect(kk_range_last(p) == 9)
        #expect(kk_range_count(p) == 5)
    }

    @Test func uIntProgressionFromClosedRange_stepZeroThrows() {
        var thrown = 0
        _ = __kk_uint_progression_fromClosedRange(0, 1, 10, 0, &thrown)
        #expect(thrown != 0, "step=0 must throw for UIntProgression")
    }

    // MARK: - ULongRange edge cases

    @Test func uLongRange_emptyWhenFromGtTo() {
        let empty = __kk_ulong_rangeTo(10, 1)
        #expect(RuntimeUnsignedRangeHOFKind.isEmpty(runtimeRangeBox(from: empty)!), "ULongRange from > to must be empty")
    }

    @Test func uLongRange_singleElement() {
        let r = __kk_ulong_rangeTo(42, 42)
        #expect(kk_range_count(r) == 1)
    }

    @Test func uLongRange_step2_lastAligned() {
        // (1UL..10UL step 2) -> 1,3,5,7,9; last aligned to 9
        let p = __kk_ulong_step(__kk_ulong_rangeTo(1, 10), 2)
        #expect(kk_range_first(p) == 1)
        #expect(kk_range_last(p) == 9)
        #expect(kk_range_count(p) == 5)
    }

    @Test func uLongRange_downTo_iterationOrder() {
        // (5UL downTo 1UL) -> 5,4,3,2,1
        let range = __kk_ulong_downTo(5, 1)
        let list = RuntimeUnsignedRangeHOFKind.toList(runtimeRangeBox(from: range)!)
        #expect(kk_list_size(list) == 5)
        #expect(kk_unbox_ulong(kk_list_get(list, 0)) == 5)
        #expect(kk_unbox_ulong(kk_list_get(list, 4)) == 1)
    }

    @Test func uLongRange_downTo_step3_lastAligned() {
        // (10UL downTo 1UL step 3) -> 10,7,4,1; last aligned to 1
        let range = __kk_ulong_step(__kk_ulong_downTo(10, 1), 3)
        #expect(kk_range_first(range) == 10)
        #expect(kk_range_last(range) == 1)
        #expect(kk_range_count(range) == 4)
    }

    @Test func uLongProgressionFromClosedRange_stepZeroThrows() {
        var thrown = 0
        _ = __kk_ulong_progression_fromClosedRange(0, 1, 10, 0, &thrown)
        #expect(thrown != 0, "step=0 must throw for ULongProgression")
    }

    @Test func uLongProgressionFromClosedRange_stepIntMinThrows() {
        var thrown = 0
        _ = __kk_ulong_progression_fromClosedRange(0, 1, 10, Int.min, &thrown)
        #expect(thrown != 0, "step=Int.min must throw for ULongProgression")
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Step must be greater than Long.MIN_VALUE to avoid overflow on negation.")
    }

    @Test func uLongRange_largeValues_beyondIntMax() {
        // Values beyond Int.max (represented as negative Int with UInt semantics)
        let bigStart = Int(bitPattern: UInt(4_294_967_295))   // UInt32.max
        let bigEnd = Int(bitPattern: UInt(4_294_967_298))
        let r = __kk_ulong_rangeTo(bigStart, bigEnd)
        let list = RuntimeUnsignedRangeHOFKind.toList(runtimeRangeBox(from: r)!)
        #expect(kk_list_size(list) == 4)
        #expect(kk_unbox_ulong(kk_list_get(list, 0)) == bigStart)
        #expect(kk_unbox_ulong(kk_list_get(list, 3)) == bigEnd)
    }

    @Test func uLongRange_untilHighValues() {
        // Exercise the unsigned rangeUntil helper on values above Int.max.
        let start = Int(bitPattern: UInt.max - 3)
        let end = Int(bitPattern: UInt.max - 1)
        let range = __kk_op_ulong_rangeUntil(start, end)
        #expect(kk_range_count(range) == 2)
        let list = RuntimeUnsignedRangeHOFKind.toList(runtimeRangeBox(from: range)!)
        #expect(kk_list_size(list) == 2)
        #expect(kk_unbox_ulong(kk_list_get(list, 0)) == start)
        #expect(kk_unbox_ulong(kk_list_get(list, 1)) == Int(bitPattern: UInt.max - 2))
    }

    // MARK: - ClosedRange contract (IntRange)

    @Test func closedRangeContract_firstIncluded() {
        let r = kk_op_rangeTo(3, 7)
        #expect(kk_range_contains(r, kk_range_first(r)) == 1, "first must be contained in ClosedRange")
    }

    @Test func closedRangeContract_lastIncluded() {
        let r = kk_op_rangeTo(3, 7)
        #expect(kk_range_contains(r, kk_range_last(r)) == 1, "last must be contained in ClosedRange")
    }

    @Test func closedRangeContract_adjacentToFirstExcluded() {
        let r = kk_op_rangeTo(3, 7)
        #expect(kk_range_contains(r, kk_range_first(r) - 1) == 0, "first-1 must not be contained")
    }

    @Test func closedRangeContract_adjacentToLastExcluded() {
        let r = kk_op_rangeTo(3, 7)
        #expect(kk_range_contains(r, kk_range_last(r) + 1) == 0, "last+1 must not be contained")
    }

    // MARK: - OpenEndRange contract (rangeUntil / ..<)

    @Test func openEndRangeContract_endExcluded() {
        let r = __kk_op_rangeUntil(3, 7)
        #expect(kk_range_contains(r, 7) == 0, "end must NOT be contained in OpenEndRange (..<)")
    }

    @Test func openEndRangeContract_startIncluded() {
        let r = __kk_op_rangeUntil(3, 7)
        #expect(kk_range_contains(r, 3) == 1, "start must be contained in OpenEndRange")
    }

    @Test func openEndRangeContract_endMinus1Included() {
        let r = __kk_op_rangeUntil(3, 7)
        #expect(kk_range_contains(r, 6) == 1, "end-1 must be contained in OpenEndRange")
    }

    @Test func openEndRangeContract_endExclusiveMatchesUpperBound() {
        let closed = kk_op_rangeTo(3, 7)
        var thrown = -1
        #expect(kk_range_endExclusive(closed, &thrown) == 8, "ClosedRange endExclusive should be last + 1")
        #expect(thrown == 0)

        let open = __kk_op_rangeUntil(3, 7)
        thrown = -1
        #expect(kk_range_endExclusive(open, &thrown) == 7, "OpenEndRange endExclusive should match the exclusive upper bound")
        #expect(thrown == 0)
    }

    @Test func closedRangeContract_maximumEndExclusiveThrows() throws {
        let range = kk_op_rangeTo(Int(Int32.max) - 1, Int(Int32.max))
        var thrown = 0
        #expect(kk_range_endExclusive(range, &thrown) == runtimeExceptionCaughtSentinel)
        let box = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeIllegalStateExceptionBox.self))
    }

    // MARK: - Iterator protocol correctness

    @Test func iterator_withoutThrownChannel_preservesRangeIteration() {
        let range = kk_op_rangeTo(1, 2)
        let iterator = kk_range_iterator(range)

        #expect(kk_range_hasNext(iterator) == 1)
        #expect(kk_range_next(iterator) == 1)
        #expect(kk_range_hasNext(iterator) == 1)
        #expect(kk_range_next(iterator) == 2)
        #expect(kk_range_hasNext(iterator) == 0)
    }

    @Test func iterator_stepsCorrectly_ascending() {
        let range = kk_op_rangeTo(1, 4)
        let iter = kk_range_iterator(range, nil)
        var values: [Int] = []
        while kk_range_hasNext(iter) != 0 {
            values.append(kk_range_next(iter))
        }
        #expect(values == [1, 2, 3, 4])
    }

    @Test func iterator_stepsCorrectly_descending() {
        let range = __kk_op_downTo(4, 1)
        let iter = kk_range_iterator(range, nil)
        var values: [Int] = []
        while kk_range_hasNext(iter) != 0 {
            values.append(kk_range_next(iter))
        }
        #expect(values == [4, 3, 2, 1])
    }

    @Test func iterator_emptyRange_hasNextFalseImmediately() {
        let empty = kk_op_rangeTo(5, 1)
        let iter = kk_range_iterator(empty, nil)
        #expect(kk_range_hasNext(iter) == 0, "hasNext on empty range must be false immediately")
    }

    @Test func iterator_withStep_yieldsAlignedValues() {
        // (1..10 step 3) -> 1,4,7,10
        let range = __kk_op_step(kk_op_rangeTo(1, 10), 3, nil)
        let iter = kk_range_iterator(range, nil)
        var values: [Int] = []
        while kk_range_hasNext(iter) != 0 {
            values.append(kk_range_next(iter))
        }
        #expect(values == [1, 4, 7, 10])
    }

    // BUG-198: the compiler-lowered fast path must match RangeIterators.kt,
    // including stopping after an arithmetic overflow instead of wrapping into
    // another valid-looking element.
    @Test func forInFastPath_stepsAndStopsAtOverflow() {
        let range = kk_op_rangeTo(Int.max - 1, Int.max)
        let iter = kk_range_for_in_iterator(range)
        var values: [Int] = []
        while kk_range_for_in_hasNext(iter) != 0 {
            values.append(kk_range_for_in_next(iter))
        }
        #expect(values == [Int.max - 1, Int.max])
        #expect(kk_range_for_in_hasNext(iter) == 0)
    }

    @Test func forInFastPath_descendingStopsAtUnderflow() {
        let range = __kk_op_downTo(Int.min + 1, Int.min)
        let iter = kk_range_for_in_iterator(range)
        var values: [Int] = []
        while kk_range_for_in_hasNext(iter) != 0 {
            values.append(kk_range_for_in_next(iter))
        }
        #expect(values == [Int.min + 1, Int.min])
        #expect(kk_range_for_in_hasNext(iter) == 0)
    }

    @Test func forInFastPath_emptyAndSteppedRanges() {
        let empty = kk_range_for_in_iterator(kk_op_rangeTo(5, 1))
        #expect(kk_range_for_in_hasNext(empty) == 0)

        let stepped = __kk_op_step(kk_op_rangeTo(1, 10), 3, nil)
        let iter = kk_range_for_in_iterator(stepped)
        var values: [Int] = []
        while kk_range_for_in_hasNext(iter) != 0 {
            values.append(kk_range_for_in_next(iter))
        }
        #expect(values == [1, 4, 7, 10])
    }

    // MARK: - sum / isEmpty on progressions

    @Test func progressionSum_empty() {
        let empty = kk_op_rangeTo(5, 1)
        #expect(kk_range_sum(empty) == 0)
    }

    @Test func progressionSum_singleElement() {
        let single = kk_op_rangeTo(7, 7)
        #expect(kk_range_sum(single) == 7)
    }

    @Test func progressionSum_ascending() {
        // 1+2+3+4+5 = 15
        let r = kk_op_rangeTo(1, 5)
        #expect(kk_range_sum(r) == 15)
    }

    @Test func progressionSum_descendingWithStep() {
        // (10 downTo 1 step 3) -> 10,7,4,1 -> sum=22
        let r = __kk_op_step(__kk_op_downTo(10, 1), 3, nil)
        #expect(kk_range_sum(r) == 22)
    }

    // MARK: - Boundary iteration termination (KUU-819)
    //
    // A signed range whose inclusive endpoint sits at an Int/Long boundary
    // must stop after emitting it: the wrapping advance used to re-enter a
    // valid-looking element near the opposite bound and walk almost the
    // whole 64-bit domain. Every traversal surface is covered here — shared
    // HOF traverse, reversed traverse, the explicit iterator, sum, and the
    // take/drop/sorted list builders.

    @Test func boundarySingleton_longMaxToMax_toList() {
        let range = kk_long_rangeTo(Int.max, Int.max)
        let list = kk_long_range_toList(range)
        #expect(kk_list_size(list) == 1)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == Int.max)
    }

    @Test func boundarySingleton_longMinToMin_toList() {
        let range = kk_long_rangeTo(Int.min, Int.min)
        let list = kk_long_range_toList(range)
        #expect(kk_list_size(list) == 1)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == Int.min)
    }

    @Test func boundarySingleton_intMaxToMax_toListAndSum() {
        let range = kk_op_rangeTo(Int.max, Int.max)
        let list = kk_range_toList(range)
        #expect(kk_list_size(list) == 1)
        let longRange = kk_long_rangeTo(Int.max, Int.max)
        #expect(kk_range_sum(longRange) == Int.max)
    }

    @Test func boundaryEndingProgression_longToListTerminates() {
        // last lands exactly on Int.max — the advance past it must not wrap.
        let progression = __kk_long_progression_fromClosedRange(0, Int.max - 4, Int.max, 2, nil)
        let list = kk_long_range_toList(progression)
        #expect(kk_list_size(list) == 3)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == Int.max - 4)
        #expect(kk_unbox_long(kk_list_get(list, 2)) == Int.max)
    }

    @Test func boundaryEndingProgression_longDescendingToMin() {
        let progression = __kk_long_progression_fromClosedRange(0, Int.min + 4, Int.min, -2, nil)
        let list = kk_long_range_toList(progression)
        #expect(kk_list_size(list) == 3)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == Int.min + 4)
        #expect(kk_unbox_long(kk_list_get(list, 2)) == Int.min)
    }

    @Test func boundaryEndingRange_reversedToListTerminates() {
        let rev = kk_range_reversed(kk_long_rangeTo(Int.max - 2, Int.max))
        let list = kk_long_range_toList(rev)
        #expect(kk_list_size(list) == 3)
        #expect(kk_unbox_long(kk_list_get(list, 0)) == Int.max)
        #expect(kk_unbox_long(kk_list_get(list, 2)) == Int.max - 2)
    }

    @Test func boundaryReversedTraverse_lastMatchTerminates() {
        // runtimeSignedRangeTraverseReversed starts at `last` and walks
        // toward `first`; a singleton at Int.min used to wrap to Int.max.
        let range = kk_long_rangeTo(Int.min, Int.min)
        let result = kk_range_findLast(range, unsafeBitCast(rangePredicateNever, to: Int.self), 0, nil)
        #expect(result == runtimeNullSentinelInt)
    }

    @Test func boundaryIterator_int_staysExhaustedAfterEndpoint() {
        let iter = kk_range_iterator(kk_op_rangeTo(Int.max, Int.max), nil)
        #expect(kk_range_hasNext(iter) == 1)
        #expect(kk_range_next(iter) == Int.max)
        #expect(kk_range_hasNext(iter) == 0)
        // Exhaustion is permanent: further next() calls must not reactivate
        // the iterator by wrapping into the opposite boundary.
        _ = kk_range_next(iter)
        _ = kk_range_next(iter)
        #expect(kk_range_hasNext(iter) == 0)
    }

    @Test func boundaryIterator_int_multiElementEndingAtMax() {
        let iter = kk_range_iterator(kk_op_rangeTo(Int.max - 1, Int.max), nil)
        var values: [Int] = []
        while kk_range_hasNext(iter) != 0 {
            values.append(kk_range_next(iter))
        }
        #expect(values == [Int.max - 1, Int.max])
    }

    @Test func boundaryIterator_long_staysExhaustedAfterEndpoint() {
        let iter = kk_long_range_iterator(kk_long_rangeTo(Int.max, Int.max))
        #expect(kk_range_hasNext(iter) == 1)
        #expect(kk_range_next(iter) == Int.max)
        #expect(kk_range_hasNext(iter) == 0)
        _ = kk_range_next(iter)
        #expect(kk_range_hasNext(iter) == 0)
    }

    @Test func boundaryIterator_long_descendingToMin() {
        let iter = kk_long_range_iterator(__kk_long_progression_fromClosedRange(0, Int.min + 1, Int.min, -1, nil))
        var values: [Int] = []
        while kk_range_hasNext(iter) != 0 {
            values.append(kk_range_next(iter))
        }
        #expect(values == [Int.min + 1, Int.min])
    }

    @Test func boundaryIterator_erasedNextThrowsAfterEndpoint() {
        let iter = kk_range_iterator(kk_op_rangeTo(Int.max - 1, Int.max), nil)
        var thrown = 0
        #expect(kk_unbox_int(kk_iterator_next(iter, &thrown)) == Int.max - 1)
        #expect(thrown == 0)
        #expect(kk_unbox_int(kk_iterator_next(iter, &thrown)) == Int.max)
        #expect(thrown == 0)
        _ = kk_iterator_next(iter, &thrown)
        #expect(thrown != 0, "iterator past the inclusive endpoint must throw NoSuchElementException")
    }

    @Test func boundaryAggregates_int_takeDropSortedSumTerminate() {
        let range = kk_op_rangeTo(Int.max - 1, Int.max)
        #expect(kk_list_size(kk_range_take(range, 5, nil)) == 2)
        #expect(kk_list_size(kk_range_drop(range, 1, nil)) == 1)
        #expect(kk_list_size(kk_range_sorted(range)) == 2)

        // Int-domain sums wrap at 32 bits: (Int32.max-2 + max-1 + max) mod 2^32.
        let sumRange = kk_op_rangeTo(2_147_483_645, 2_147_483_647)
        #expect(kk_range_sum(sumRange) == 2_147_483_642)
        // Long-domain sums keep the full 64-bit accumulator.
        let longSumRange = kk_long_rangeTo(Int.max - 2, Int.max)
        #expect(kk_range_sum(longSumRange) == 9_223_372_036_854_775_802)
    }

    @Test func boundaryAggregates_int_descendingToMin() {
        let range = __kk_op_downTo(Int.min + 1, Int.min)
        // intProgression sums truncate to 32 bits: elements min+1 -> 1, min -> 0.
        #expect(kk_range_sum(range) == 1)
        #expect(kk_list_size(kk_range_take(range, 5, nil)) == 2)
        #expect(kk_list_size(kk_range_sorted(range)) == 2)

        let longRange = __kk_long_progression_fromClosedRange(0, Int.min + 1, Int.min, -1, nil)
        #expect(kk_range_sum(longRange) == 1)
    }

    @Test func boundaryCharProgression_largeStepTerminates() {
        // 'a'..'\uFFFF' step Int.max — the aligned last is 'a' itself; the
        // advance must stop instead of wrapping the Int accumulator.
        let aScalar = Int(Unicode.Scalar("a").value)
        let maxScalar = 0xFFFF
        let progression = __kk_char_progression_fromClosedRange(
            0,
            kk_box_char(aScalar),
            kk_box_char(maxScalar),
            1,
            nil
        )
        let stepped = __kk_char_range_step(progression, Int.max, nil)
        let list = kk_char_range_toList(stepped)
        #expect(kk_list_size(list) == 1)
        #expect(kk_unbox_char(kk_list_get(list, 0)) == aScalar)
    }

    @Test func boundaryContains_fullSpanSteppedRangeDoesNotTrap() {
        // (Int.min..Int.max step 3): element - first exceeds Int64 range;
        // Int.max is reachable since the unsigned distance is 2^64-1 (mod 3 == 0).
        let range = __kk_op_step(kk_op_rangeTo(Int.min, Int.max), 3, nil)
        #expect(kk_op_contains(range, Int.max) == 1)
        #expect(kk_range_contains(range, Int.max) == 1)
        #expect(kk_op_contains(range, Int.max - 1) == 0)
    }

    @Test func boundaryContains_fullSpanDescendingRangeDoesNotTrap() {
        let range = __kk_op_step(__kk_op_downTo(Int.max, Int.min), 3, nil)
        #expect(kk_op_contains(range, Int.min) == 1)
        #expect(kk_range_contains(range, registerRuntimeObject(RuntimeIntBox(Int.min))) == 1)
        #expect(kk_op_contains(range, Int.min + 1) == 0)
    }

    @Test func boundarySum_intKindWrapsTo32Bits() {
        // (Int.MIN..Int.MIN+2).sum() wraps in Int32 arithmetic -> -2147483645
        let range = kk_op_rangeTo(-2_147_483_648, -2_147_483_646)
        #expect(kk_range_sum(range) == -2_147_483_645)
        // Long sums wrap at the full 64-bit boundary instead.
        let longRange = kk_long_rangeTo(Int.min, Int.min + 2)
        #expect(kk_range_sum(longRange) == -9_223_372_036_854_775_805)
    }

    @Test func boundaryStep_fullSpanAlignsLastToBoundary() {
        // distance = 2^64-1 is a multiple of 3, so `last` stays at Int.max.
        let stepped = __kk_op_step(kk_op_rangeTo(Int.min, Int.max), 3, nil)
        #expect(kk_range_last(stepped) == Int.max)
        let even = __kk_op_step(kk_op_rangeTo(Int.min, Int.max), 2, nil)
        #expect(kk_range_last(even) == Int.max - 1)
    }
}

private let rangePredicateNever: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _ in
    0
}

extension RuntimeRangeProgressionEdgeCaseTests {
    @Test(arguments: [false, true])
    func longProgressionCountUsesFullWidthEndpointDistance(descending: Bool) throws {
        let start = descending ? Int.max : Int.min
        let end = descending ? Int.min : Int.max
        let step = descending ? -Int.max : Int.max
        var thrown = 0
        let progression = __kk_long_progression_fromClosedRange(0, start, end, step, &thrown)
        try #require(thrown == 0)
        #expect(kk_range_count(progression) == 3)
    }

    @Test(arguments: [false, true])
    func longProgressionCountKeepsLargestRepresentableKotlinInt(descending: Bool) throws {
        let start = descending ? Int.max : Int.min
        let step = 1 << 33
        let distance = UInt(step) * UInt(Int32.max - 1)
        let startBits = UInt(bitPattern: start)
        let end = Int(bitPattern: descending ? startBits &- distance : startBits &+ distance)
        var thrown = 0
        let progression = __kk_long_progression_fromClosedRange(0, start, end, descending ? -step : step, &thrown)
        try #require(thrown == 0)
        #expect(kk_range_count(progression) == Int(Int32.max))
    }
}
