#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarConstructorFoldTests {
    @Test
    func repeatedWallTimeUsesLaterOccurrenceWhileGapsStayLenient() {
        let cases: [(zone: String, year: Int, month: Int, day: Int, hour: Int, minute: Int, seconds: Int)] = [
            ("UTC", 2024, 10, 3, 1, 30, 1_730_597_417),
            ("America/New_York", 2024, 10, 3, 1, 30, 1_730_615_417),
            ("America/New_York", 2024, 2, 10, 2, 30, 1_710_055_817),
            ("Australia/Lord_Howe", 2024, 3, 7, 1, 45, 1_712_416_517),
            ("Europe/Berlin", 2024, 9, 27, 2, 30, 1_729_992_617),
            ("Pacific/Apia", 2011, 11, 30, 1, 30, 1_325_244_617),
        ]
        for row in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(row.zone))
            let calendar = __kk_calendar_create_fields(
                zone, row.year, row.month, row.day, row.hour, row.minute, 17
            )
            #expect(__kk_calendar_get_time_in_millis(calendar) == row.seconds * 1_000)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarDayOfYearTests {
    @Test
    func dayOfYearWritesAnchorToJanuaryAndNormalizeAcrossYears() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let calendar = __kk_calendar_create(zone)
        // June 15, 13:27:42 UTC in common and leap years.
        let cases: [(base: Int, value: Int, seconds: Int, ordinal: Int)] = [
            (1_686_835_662, 1, 1_672_579_662, 1),
            (1_686_835_662, 60, 1_677_677_262, 60),
            (1_686_835_662, 366, 1_704_115_662, 1),
            (1_718_458_062, 0, 1_704_029_262, 365),
            (1_718_458_062, 60, 1_709_213_262, 60),
            (1_718_458_062, 366, 1_735_651_662, 366),
            (1_718_458_062, 367, 1_735_738_062, 1),
        ]
        for row in cases {
            __kk_calendar_set_time_in_millis(calendar, row.base * 1_000)
            __kk_calendar_set_field(calendar, 6, row.value)
            #expect(__kk_calendar_get_time_in_millis(calendar) == row.seconds * 1_000)
            #expect(__kk_calendar_get_field(calendar, 6) == row.ordinal)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarWallTimeArithmeticTests {
    @Test
    func amPmAndWeekOrdinalUseJavaUnits() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let calendar = __kk_calendar_create(zone)
        for amount in [-3, -1, 0, 1, 2, 3] {
            __kk_calendar_set_time_in_millis(calendar, 0)
            __kk_calendar_add_field(calendar, 9, amount) // AM_PM
            #expect(__kk_calendar_get_time_in_millis(calendar) == amount * 43_200_000)
            __kk_calendar_set_time_in_millis(calendar, 0)
            __kk_calendar_add_field(calendar, 8, amount) // DAY_OF_WEEK_IN_MONTH
            #expect(__kk_calendar_get_time_in_millis(calendar) == amount * 604_800_000)
        }
    }

    @Test
    func dayBasedAdditionKeepsJavaWallTimeAcrossOffsetTransitions() {
        // Fixed stock JDK oracle: gap, repeated hour, half-hour DST, and a
        // skipped civil date. A zero addition must preserve fold identity.
        let cases: [(String, Int, Int, Int, Int)] = [
            ("America/New_York", 1_710_010_800_000, 9, 1, 1_710_050_400_000),
            ("America/New_York", 1_710_010_800_000, 8, 1, 1_710_612_000_000),
            ("America/New_York", 1_730_656_800_000, 9, -1, 1_730_613_600_000),
            ("America/New_York", 1_730_613_600_000, 9, 0, 1_730_613_600_000),
            ("Australia/Lord_Howe", 1_728_099_000_000, 9, 1, 1_728_140_400_000),
            ("Pacific/Apia", 1_325_152_800_000, 9, 2, 1_325_239_200_000),
            ("Pacific/Apia", 1_325_152_800_000, 9, 3, 1_325_282_400_000),
        ]
        for (identifier, start, field, amount, expected) in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
            let calendar = __kk_calendar_create(zone)
            __kk_calendar_set_time_in_millis(calendar, start)
            __kk_calendar_add_field(calendar, field, amount)
            #expect(__kk_calendar_get_time_in_millis(calendar) == expected)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarWeekdayMaximumTests {
    @Test
    func actualWeekdayOrdinalMaximumCountsTheCurrentWeekday() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        // February 2024 has five Thursdays, but only four Fridays.
        // January 1999 has five Sundays, Fridays and Saturdays.
        let cases: [(year: Int, month: Int, day: Int, expected: Int)] = [
            (2024, 1, 1, 5), (2024, 1, 2, 4),
            (2024, 1, 22, 5), (2024, 1, 23, 4),
            (2024, 1, 29, 5), (2023, 1, 28, 4),
            (1999, 0, 3, 5), (1999, 0, 4, 4),
            (1999, 0, 31, 5),
        ]
        for row in cases {
            let calendar = __kk_calendar_create_fields(zone, row.year, row.month, row.day, 13, 0, 0)
            #expect(__kk_calendar_get_actual_maximum(calendar, 8) == row.expected)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeCalendarMillisecondTests {
    @Test
    func exactMillisecondsRoundTripAcrossTheEpoch() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let calendar = __kk_calendar_create(zone)
        for milliseconds: Int in [-1_499, -499, -1, 0, 1, 502, 507, 999, 1_502, 1_700_000_000_999] {
            __kk_calendar_set_time_in_millis(calendar, milliseconds)
            #expect(__kk_calendar_get_time_in_millis(calendar) == milliseconds)
            #expect(__kk_calendar_get_field(calendar, 14) == (milliseconds % 1_000 + 1_000) % 1_000)
        }
    }

    @Test
    func addAndSetMillisecondFieldsUseMillisecondUnits() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let calendar = __kk_calendar_create(zone)
        for base: Int in [-1_001, -999, -1, 0, 1, 502, 999, 1_700_000_000_999] {
            for amount in [-1_001, -1, 0, 1, 2, 1_001] {
                __kk_calendar_set_time_in_millis(calendar, base)
                __kk_calendar_add_field(calendar, 14, amount)
                #expect(__kk_calendar_get_time_in_millis(calendar) == base + amount)
            }
            for value in [0, 1, 502, 999] {
                __kk_calendar_set_time_in_millis(calendar, base)
                __kk_calendar_set_field(calendar, 14, value)
                let expected = base - ((base % 1_000 + 1_000) % 1_000) + value
                #expect(__kk_calendar_get_time_in_millis(calendar) == expected)
                #expect(__kk_calendar_get_field(calendar, 14) == value)
            }
        }
    }

    @Test
    func newlyCreatedCalendarStartsAtCurrentIntegralMilliseconds() {
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let before = Int((Date().timeIntervalSince1970 * 1_000).rounded(.down))
        let calendar = __kk_calendar_create(zone)
        let after = Int((Date().timeIntervalSince1970 * 1_000).rounded(.down))
        let actual = __kk_calendar_get_time_in_millis(calendar)
        #expect(actual >= before && actual <= after)
    }
}
#endif
