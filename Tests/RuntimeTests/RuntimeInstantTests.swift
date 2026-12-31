#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeInstantTests {
    @Test
    func testInstantFromEpochMillisecondsUsesValueEquality() {
        let first = kk_instant_from_epoch_millis(0)
        let second = kk_instant_from_epoch_millis(0)

        #expect(kk_instant_compare(first, second) == 0)
        #expect(kk_structural_eq(first, second) == 1)
        #expect(kk_structural_ne(first, second) == 0)
        #expect(kk_any_hashCode(first, 0) == kk_any_hashCode(second, 0))
    }

    @Test
    func testInstantFactoriesAndArithmeticPreserveNominalCastIdentity() {
        let token = nominalTypeToken(for: "kotlin.time.Instant")
        let instant = kk_instant_from_epoch_millis(1_000)
        let second = kk_instant_from_epoch_seconds(2, 0)
        let duration = kk_instant_until(instant, second)
        let date = kk_instant_to_foundation_date(instant)
        let clock = kk_time_source_as_clock(0, instant)
        let instants = [
            instant,
            second,
            kk_instant_now(),
            kk_clock_system_now(),
            kk_clock_now(clock),
            kk_foundation_date_to_kotlin_instant(date),
            kk_instant_plus_duration(instant, duration),
            kk_instant_minus_duration(second, duration),
        ]
        for value in instants {
            var thrown = 0
            #expect(kk_op_is(value, token) != 0)
            #expect(kk_op_cast(value, token, &thrown) == value)
            #expect(thrown == 0)
        }
        #expect(kk_op_is(date, token) == 0)
        #expect(kk_op_is(duration, token) == 0)
        var thrown = 0
        #expect(kk_op_cast(date, token, &thrown) == 0)
        #expect(throwableBox(from: thrown)?.exceptionFQName == "kotlin.ClassCastException")
    }

    @Test
    func testInstantHashCodeMatchesKotlinFormula() {
        let instant = kk_instant_from_epoch_seconds(1, 500_000_000)

        #expect(kk_any_hashCode(instant, 0) == -269_803_775)
    }

    @Test
    func testInstantAnyStringUsesIsoRepresentation() {
        let instant = kk_instant_from_epoch_seconds(1, 500_000_000)
        let rendered = kk_any_member_to_string(instant)

        #expect(extractString(from: rendered) == "1970-01-01T00:00:01.500Z")
    }

    @Test
    func testInstantFractionFormattingPreservesThreeSixNineDigits() {
        let cases: [(Int, Int, String)] = [
            (0, 0, "1970-01-01T00:00:00Z"),
            (0, 1, "1970-01-01T00:00:00.000000001Z"),
            (0, 999, "1970-01-01T00:00:00.000000999Z"),
            (0, 1_000, "1970-01-01T00:00:00.000001Z"),
            (0, 999_000, "1970-01-01T00:00:00.000999Z"),
            (0, 999_999, "1970-01-01T00:00:00.000999999Z"),
            (0, 1_000_000, "1970-01-01T00:00:00.001Z"),
            (0, 123_000_000, "1970-01-01T00:00:00.123Z"),
            (0, 123_456_000, "1970-01-01T00:00:00.123456Z"),
            (0, 123_456_789, "1970-01-01T00:00:00.123456789Z"),
            (0, 999_000_000, "1970-01-01T00:00:00.999Z"),
            (0, 999_999_000, "1970-01-01T00:00:00.999999Z"),
            (0, 999_999_999, "1970-01-01T00:00:00.999999999Z"),
            (0, -1, "1969-12-31T23:59:59.999999999Z"),
            (0, 1_000_000_000, "1970-01-01T00:00:01Z"),
            (-1, 1_001_000_000, "1970-01-01T00:00:00.001Z"),
        ]
        for (seconds, nanos, expected) in cases {
            let instant = kk_instant_from_epoch_seconds(seconds, nanos)
            #expect(extractString(from: kk_any_member_to_string(instant)) == expected)
        }
    }

    @Test
    func testInstantFromEpochSecondsPreservesAndNormalizesNanoseconds() {
        let instant = kk_instant_from_epoch_seconds(1_700_000_000, 123_456_789)

        #expect(kk_instant_epoch_seconds(instant) == 1_700_000_000)
        #expect(kk_instant_nano_of_second(instant) == 123_456_789)
        #expect(kk_instant_to_epoch_millis(instant) == 1_700_000_000_123)

        let adjusted = kk_instant_from_epoch_seconds(1, 1_500_000_000)
        #expect(kk_instant_epoch_seconds(adjusted) == 2)
        #expect(kk_instant_nano_of_second(adjusted) == 500_000_000)
        #expect(kk_instant_to_epoch_millis(adjusted) == 2_500)
    }

    @Test
    func testInstantEpochAdjustmentNormalizesFullWidthAndClampsToKotlinBounds() {
        let cases: [(Int, Int, Int, Int)] = [
            (1, 1_500_000_000, 2, 500_000_000),
            (1, 3_500_000_000, 4, 500_000_000),
            (1, -3_500_000_000, -3, 500_000_000),
            (0, Int.max, 9_223_372_036, 854_775_807),
            (0, Int.min, -9_223_372_037, 145_224_192),
            (Int.max, Int.max, 31_556_889_864_403_199, 999_999_999),
            (Int.min, Int.min, -31_557_014_167_219_200, 0),
            (31_556_889_864_403_199, 999_999_999, 31_556_889_864_403_199, 999_999_999),
            (31_556_889_864_403_199, 1_000_000_000, 31_556_889_864_403_199, 999_999_999),
            (-31_557_014_167_219_200, -1, -31_557_014_167_219_200, 0),
            (-31_557_014_167_219_200, 1, -31_557_014_167_219_200, 1),
            (Int.max, Int.min, 31_556_889_864_403_199, 999_999_999),
            (Int.min, Int.max, -31_557_014_167_219_200, 0),
        ]
        for (seconds, adjustment, expectedSeconds, expectedNanos) in cases {
            let instant = kk_instant_from_epoch_seconds(seconds, adjustment)
            #expect(kk_instant_epoch_seconds(instant) == expectedSeconds)
            #expect(kk_instant_nano_of_second(instant) == expectedNanos)
        }
    }

    @Test
    func testInstantDurationArithmeticClampsToKotlinBounds() {
        let minimum = kk_instant_from_epoch_seconds(Int.min, 0)
        let maximum = kk_instant_from_epoch_seconds(Int.max, 0)
        let epoch = kk_instant_from_epoch_seconds(0, 0)
        let oneNano = kk_duration_toDuration_long(1, 0)
        let negativeNano = kk_duration_toDuration_long(-1, 0)
        let positiveInfinity = kk_duration_infinite()
        let negativeInfinity = kk_duration_unary_minus(positiveInfinity)
        for instant in [minimum, epoch, maximum] {
            #expect(kk_instant_compare(kk_instant_plus_duration(instant, positiveInfinity), maximum) == 0)
            #expect(kk_instant_compare(kk_instant_minus_duration(instant, positiveInfinity), minimum) == 0)
            #expect(kk_instant_compare(kk_instant_plus_duration(instant, negativeInfinity), minimum) == 0)
            #expect(kk_instant_compare(kk_instant_minus_duration(instant, negativeInfinity), maximum) == 0)
        }
        #expect(kk_instant_compare(kk_instant_plus_duration(maximum, oneNano), maximum) == 0)
        #expect(kk_instant_compare(kk_instant_minus_duration(minimum, oneNano), minimum) == 0)
        #expect(kk_instant_compare(kk_instant_plus_duration(minimum, negativeNano), minimum) == 0)
        #expect(kk_instant_compare(kk_instant_minus_duration(maximum, negativeNano), maximum) == 0)
        let beforeMaximum = kk_instant_minus_duration(maximum, oneNano)
        #expect(kk_instant_epoch_seconds(beforeMaximum) == 31_556_889_864_403_199)
        #expect(kk_instant_nano_of_second(beforeMaximum) == 999_999_998)
        let afterMinimum = kk_instant_plus_duration(minimum, oneNano)
        #expect(kk_instant_epoch_seconds(afterMinimum) == -31_557_014_167_219_200)
        #expect(kk_instant_nano_of_second(afterMinimum) == 1)
    }

    @Test
    func testInstantEpochMillisecondsForBeforeEpochValues() {
        let beforeEpoch = kk_instant_from_epoch_seconds(-2, 500_000_000)

        #expect(kk_instant_epoch_seconds(beforeEpoch) == -2)
        #expect(kk_instant_nano_of_second(beforeEpoch) == 500_000_000)
        #expect(kk_instant_to_epoch_millis(beforeEpoch) == -1_500)
    }

    @Test
    func testInstantFoundationDateBridgeRoundTripsEpochMilliseconds() {
        let instant = kk_instant_from_epoch_seconds(-1, 250_000_000)
        let foundationDate = kk_instant_to_foundation_date(instant)

        let roundTripped = kk_foundation_date_to_kotlin_instant(foundationDate)
        #expect(kk_instant_compare(roundTripped, instant) == 0)
        #expect(kk_instant_to_epoch_millis(roundTripped) == -750)
    }

    @Test
    func testInstantUntilMatchesExpectedDuration() {
        let start = kk_instant_from_epoch_millis(1_000)
        let end = kk_instant_from_epoch_millis(3_000)

        let duration = kk_instant_until(start, end)

        #expect(durationInWholeSeconds(duration) == 2)
        #expect(durationInWholeMilliseconds(duration) == 2_000)
    }

    @Test
    func testInstantCompareAndUntilKeepOperandOrder() {
        let a = kk_instant_from_epoch_seconds(-1, 999_999_999)
        let b = kk_instant_from_epoch_seconds(0, 0)
        let c = kk_instant_from_epoch_seconds(0, 1)
        #expect(kk_instant_epoch_seconds(a) == -1)
        #expect(kk_instant_nano_of_second(a) == 999_999_999)
        #expect(kk_instant_compare(a, b) == -1)
        #expect(kk_instant_compare(b, a) == 1)
        #expect(kk_instant_compare(b, c) == -1)
        #expect(kk_instant_compare(c, b) == 1)
        #expect(kk_instant_compare(a, a) == 0)
        #expect(kk_instant_until(a, c) == kk_duration_toDuration_long(2, 0))
        #expect(kk_instant_until(c, a) == kk_duration_toDuration_long(-2, 0))
        #expect(kk_instant_until(a, a) == kk_duration_toDuration_long(0, 0))
    }

    @Test
    func testInstantDistantPropertiesUseKotlinThresholds() {
        let ordinary = kk_instant_from_epoch_millis(0)
        #expect(kk_instant_is_distant_past(ordinary) == 0)
        #expect(kk_instant_is_distant_future(ordinary) == 0)

        let distantPast = kk_instant_from_epoch_millis(-3_217_862_419_200_001)
        let justAfterDistantPast = kk_instant_from_epoch_millis(-3_217_862_419_200_000)
        #expect(kk_instant_is_distant_past(distantPast) == 1)
        #expect(kk_instant_is_distant_past(justAfterDistantPast) == 0)

        let distantFuture = kk_instant_from_epoch_millis(3_093_527_980_800_000)
        let justBeforeDistantFuture = kk_instant_from_epoch_millis(3_093_527_980_799_999)
        #expect(kk_instant_is_distant_future(distantFuture) == 1)
        #expect(kk_instant_is_distant_future(justBeforeDistantFuture) == 0)
    }
}
#endif
