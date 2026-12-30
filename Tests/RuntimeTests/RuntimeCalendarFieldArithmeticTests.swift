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
    @Test func pendingWeekWritesUseCivilFieldsUntilMaterialized() {
        let cases: [(String, [(Int, Int)], [Int])] = [
            ("woy-dow-dom", [(3, 8), (7, 4), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("woy-dow-get-dom", [(3, 8), (7, 4), (-1, 0), (5, 20)], [1708435662000, 2024, 1, 20, 8, 4, 3, 3, 13]),
            ("woy-dom", [(3, 8), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("standalone-dow-dom", [(7, 2), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("wom-dow-dom", [(4, 3), (7, 6), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("ordinal-dow-dom", [(8, 2), (7, 4), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("month-before-week-dom", [(2, 8), (3, 8), (7, 4), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("year-before-week-dom", [(1, 2025), (3, 8), (7, 4), (5, 20)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("month-after-week-dom", [(3, 8), (7, 4), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("year-after-week-dom", [(3, 8), (7, 4), (1, 2025), (5, 20)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("month-year-after-week-dom", [(3, 8), (7, 4), (2, 8), (1, 2025), (5, 20)], [1758374862000, 2025, 8, 20, 38, 3, 7, 3, 13]),
            ("week-dom-dom", [(3, 8), (7, 4), (5, 20), (5, 22)], [1719062862000, 2024, 5, 22, 25, 4, 7, 4, 13]),
            ("week-dom-week", [(3, 8), (7, 4), (5, 20), (3, 12)], [1710941262000, 2024, 2, 20, 12, 4, 4, 3, 13]),
            ("week-dom-get-week", [(3, 8), (7, 4), (5, 20), (-1, 0), (3, 12)], [1711027662000, 2024, 2, 21, 12, 4, 5, 3, 13]),
            ("hour-after-week-dom", [(3, 8), (7, 4), (11, 5), (5, 20)], [1718861262000, 2024, 5, 20, 25, 4, 5, 3, 5]),
            ("explicit-dom-year-week-dom", [(5, 4), (1, 2025), (3, 8), (5, 20)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("week-year-roll-dom", [(3, 54), (7, 2), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("week-year-roll-get-dom", [(3, 54), (7, 2), (-1, 0), (5, 20)], [1737379662000, 2025, 0, 20, 4, 4, 2, 3, 13]),
            ("woy-wom-dow", [(3, 8), (4, 3), (7, 6)], [1718371662000, 2024, 5, 14, 24, 3, 6, 2, 13]),
            ("woy-ordinal-dow", [(3, 8), (8, 2), (7, 4)], [1718198862000, 2024, 5, 12, 24, 3, 4, 2, 13]),
            ("woy-wom-dow-dom", [(3, 8), (4, 3), (7, 6), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("wom-overflow-dow", [(4, 8), (7, 2)], [1721050062000, 2024, 6, 15, 29, 3, 2, 3, 13]),
            ("wom-overflow-dow-dom", [(4, 8), (7, 2), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("ordinal-overflow-dow", [(8, 8), (7, 2)], [1721654862000, 2024, 6, 22, 30, 4, 2, 4, 13]),
            ("weekday-year-roll", [(3, 54), (7, 2)], [1736170062000, 2025, 0, 6, 2, 2, 2, 1, 13]),
            ("week-dom-overflow-dom", [(3, 8), (7, 4), (5, 45), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("week-doy-dom", [(3, 54), (7, 2), (6, 60), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("week-zone-preserve", [(3, 8), (7, 4), (11, 5), (5, 20)], [1718861262000, 2024, 5, 20, 25, 4, 5, 3, 5]),
            ("dom-week-wom", [(5, 4), (3, 8), (4, 3), (7, 6)], [1718371662000, 2024, 5, 14, 24, 3, 6, 2, 13]),
        ]
        expectCalendarFieldWrites(cases)
    }

    @Test func pendingWeekDayOfYearOverridesUseCivilYear() {
        let cases: [(String, [(Int, Int)], [Int])] = [
            ("week-roll-doy", [(3, 54), (7, 2), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-roll-read-doy", [(3, 54), (7, 2), (-1, 0), (6, 60)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("plain-doy", [(6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("year-doy", [(1, 2025), (6, 60)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("year-week-roll-doy", [(1, 2025), (3, 54), (7, 2), (6, 60)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("week-roll-year-doy", [(3, 54), (7, 2), (1, 2025), (6, 60)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("week-roll-month-doy", [(3, 54), (7, 2), (2, 8), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-roll-wom-doy", [(3, 54), (7, 2), (4, 3), (7, 6), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-roll-doy-doy", [(3, 54), (7, 2), (6, 400), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-roll-doy-dom", [(3, 54), (7, 2), (6, 60), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("week-roll-doy-read-dom", [(3, 54), (7, 2), (6, 60), (-1, 0), (5, 20)], [1708435662000, 2024, 1, 20, 8, 4, 3, 3, 13]),
            ("week-roll-doy-week", [(3, 54), (7, 2), (6, 60), (3, 12)], [1710768462000, 2024, 2, 18, 12, 4, 2, 3, 13]),
            ("week-roll-doy-overflow", [(3, 54), (7, 2), (6, 400)], [1738589262000, 2025, 1, 3, 6, 2, 2, 1, 13]),
            ("week-roll-doy-zero", [(3, 54), (7, 2), (6, 0)], [1704029262000, 2023, 11, 31, 1, 6, 1, 5, 13]),
            ("week-underflow-doy", [(3, 0), (7, 2), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-underflow-read-doy", [(3, 0), (7, 2), (-1, 0), (6, 60)], [1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("wom-overflow-doy", [(4, 40), (7, 4), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("ordinal-overflow-doy", [(8, 40), (7, 4), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("weekday-alone-doy", [(7, 2), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("week-roll-hour-doy", [(3, 54), (7, 2), (11, 5), (6, 60)], [1709184462000, 2024, 1, 29, 9, 5, 5, 5, 5]),
        ]
        expectCalendarFieldWrites(cases)
    }

    @Test func pendingDayOfYearRetainsCivilFieldsUntilMaterialized() {
        let cases: [(String, [(Int, Int)], [Int])] = [
            ("plain-doy-month", [(6, 60), (2, 8)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("plain-doy-month-dom", [(6, 60), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("plain-doy-dom", [(6, 60), (5, 20)], [1718890062000, 2024, 5, 20, 25, 4, 5, 3, 13]),
            ("plain-doy-month-read-dom", [(6, 60), (2, 8), (-1, 0), (5, 20)], [1708435662000, 2024, 1, 20, 8, 4, 3, 3, 13]),
            ("plain-doy61-year", [(6, 61), (1, 2025)], [1740922062000, 2025, 2, 2, 10, 2, 1, 1, 13]),
            ("plain-doy1-year", [(6, 1), (1, 2025)], [1735738062000, 2025, 0, 1, 1, 1, 4, 1, 13]),
            ("plain-doy-overflow-year", [(6, 400), (1, 2025)], [1770211662000, 2026, 1, 4, 6, 1, 4, 1, 13]),
            ("plain-doy-zero-year", [(6, 0), (1, 2025)], [1735651662000, 2024, 11, 31, 1, 5, 3, 5, 13]),
            ("plain-doy-overflow-month", [(6, 400), (2, 8)], [1738589262000, 2025, 1, 3, 6, 2, 2, 1, 13]),
            ("plain-doy-zero-month", [(6, 0), (2, 8)], [1704029262000, 2023, 11, 31, 1, 6, 1, 5, 13]),
            ("plain-doy-month-doy", [(6, 60), (2, 8), (6, 61)], [1709299662000, 2024, 2, 1, 9, 1, 6, 1, 13]),
            ("plain-doy-month-week", [(6, 60), (2, 8), (4, 3)], [1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("plain-doy-month-weekday", [(6, 60), (2, 8), (7, 6)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("plain-doy-month-woy", [(6, 60), (2, 8), (3, 8)], [1708781262000, 2024, 1, 24, 8, 4, 7, 4, 13]),
            ("plain-doy-dom-month", [(6, 60), (5, 20), (2, 8)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("plain-month-doy-dom", [(2, 8), (6, 60), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("plain-doy-read-month", [(6, 60), (-1, 0), (2, 8)], [1727616462000, 2024, 8, 29, 40, 5, 1, 5, 13]),
            ("plain-doy61-read-year", [(6, 61), (-1, 0), (1, 2025)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("plain-month-doy-year", [(2, 8), (6, 61), (1, 2025)], [1740922062000, 2025, 2, 2, 10, 2, 1, 1, 13]),
            ("plain-doy-hour-month", [(6, 60), (11, 5), (2, 8)], [1709184462000, 2024, 1, 29, 9, 5, 5, 5, 5]),
            ("plain-doy-year-dom", [(6, 61), (1, 2025), (5, 20)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("plain-dom-month", [(5, 20), (2, 8)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("plain-month-year", [(2, 8), (1, 2025)], [1757942862000, 2025, 8, 15, 38, 3, 2, 3, 13]),
            ("plain-doy-doy-year", [(6, 61), (6, 70), (1, 2025)], [1741699662000, 2025, 2, 11, 11, 3, 3, 2, 13]),
            ("plain-doy-doy-month", [(6, 61), (6, 70), (2, 8)], [1710077262000, 2024, 2, 10, 11, 3, 1, 2, 13]),
        ]
        expectCalendarFieldWrites(cases)
    }

    @Test func activePendingWeekGroupRetainsCivilWritesAndHistory() {
        let cases: [(String, [(Int, Int)], [Int])] = [
            ("woy-only-year", [(3, 8), (1, 2025)], [1740230862000, 2025, 1, 22, 8, 4, 7, 4, 13]),
            ("woy-only-month", [(3, 8), (2, 8)], [1708781262000, 2024, 1, 24, 8, 4, 7, 4, 13]),
            ("woy-only-month-dom", [(3, 8), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("woy-only-year-month", [(3, 8), (1, 2025), (2, 8)], [1740230862000, 2025, 1, 22, 8, 4, 7, 4, 13]),
            ("wom-only-year", [(4, 3), (1, 2025)], [1750512462000, 2025, 5, 21, 25, 3, 7, 3, 13]),
            ("wom-only-month", [(4, 3), (2, 8)], [1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("wom-only-month-dom", [(4, 3), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-only-year-month", [(4, 3), (1, 2025), (2, 8)], [1758374862000, 2025, 8, 20, 38, 3, 7, 3, 13]),
            ("ordinal-only-year", [(8, 3), (1, 2025)], [1750512462000, 2025, 5, 21, 25, 3, 7, 3, 13]),
            ("ordinal-only-month", [(8, 3), (2, 8)], [1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("ordinal-only-month-dom", [(8, 3), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("ordinal-only-year-month", [(8, 3), (1, 2025), (2, 8)], [1758374862000, 2025, 8, 20, 38, 3, 7, 3, 13]),
            ("woy-wom-year", [(3, 8), (4, 3), (7, 6), (1, 2025)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("woy-wom-month", [(3, 8), (4, 3), (7, 6), (2, 8)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("woy-wom-month-dom", [(3, 8), (4, 3), (7, 6), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("woy-wom-year-month", [(3, 8), (4, 3), (7, 6), (1, 2025), (2, 8)], [1758288462000, 2025, 8, 19, 38, 3, 6, 3, 13]),
            ("wom-woy-year", [(4, 3), (3, 8), (7, 4), (1, 2025)], [1739971662000, 2025, 1, 19, 8, 4, 4, 3, 13]),
            ("wom-woy-month", [(4, 3), (3, 8), (7, 4), (2, 8)], [1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("wom-woy-month-dom", [(4, 3), (3, 8), (7, 4), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-woy-year-month", [(4, 3), (3, 8), (7, 4), (1, 2025), (2, 8)], [1739971662000, 2025, 1, 19, 8, 4, 4, 3, 13]),
            ("ordinal-wom-year", [(8, 3), (4, 2), (7, 6), (1, 2025)], [1749821262000, 2025, 5, 13, 24, 2, 6, 2, 13]),
            ("ordinal-wom-month", [(8, 3), (4, 2), (7, 6), (2, 8)], [1726234062000, 2024, 8, 13, 37, 2, 6, 2, 13]),
            ("ordinal-wom-month-dom", [(8, 3), (4, 2), (7, 6), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("ordinal-wom-year-month", [(8, 3), (4, 2), (7, 6), (1, 2025), (2, 8)], [1757683662000, 2025, 8, 12, 37, 2, 6, 2, 13]),
            ("wom-ordinal-year", [(4, 2), (8, 3), (7, 6), (1, 2025)], [1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("wom-ordinal-month", [(4, 2), (8, 3), (7, 6), (2, 8)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-ordinal-month-dom", [(4, 2), (8, 3), (7, 6), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-ordinal-year-month", [(4, 2), (8, 3), (7, 6), (1, 2025), (2, 8)], [1758288462000, 2025, 8, 19, 38, 3, 6, 3, 13]),
            ("woy-underflow-year", [(3, 0), (7, 2), (1, 2025)], [1734960462000, 2024, 11, 23, 52, 4, 2, 4, 13]),
            ("woy-underflow-month", [(3, 0), (7, 2), (2, 8)], [1703510862000, 2023, 11, 25, 52, 5, 2, 4, 13]),
            ("woy-underflow-month-dom", [(3, 0), (7, 2), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("woy-underflow-year-month", [(3, 0), (7, 2), (1, 2025), (2, 8)], [1734960462000, 2024, 11, 23, 52, 4, 2, 4, 13]),
            ("wom-underflow-year", [(4, 0), (7, 2), (1, 2025)], [1748266062000, 2025, 4, 26, 22, 5, 2, 4, 13]),
            ("wom-underflow-month", [(4, 0), (7, 2), (2, 8)], [1724678862000, 2024, 7, 26, 35, 5, 2, 4, 13]),
            ("wom-underflow-month-dom", [(4, 0), (7, 2), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-underflow-year-month", [(4, 0), (7, 2), (1, 2025), (2, 8)], [1756128462000, 2025, 7, 25, 35, 5, 2, 4, 13]),
            ("ordinal-negative-year", [(8, -1), (7, 6), (1, 2025)], [1751030862000, 2025, 5, 27, 26, 4, 6, 4, 13]),
            ("ordinal-negative-month", [(8, -1), (7, 6), (2, 8)], [1727443662000, 2024, 8, 27, 39, 4, 6, 4, 13]),
            ("ordinal-negative-month-dom", [(8, -1), (7, 6), (2, 8), (5, 20)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("ordinal-negative-year-month", [(8, -1), (7, 6), (1, 2025), (2, 8)], [1758893262000, 2025, 8, 26, 39, 4, 6, 4, 13]),
            ("woy-month-wom", [(3, 8), (7, 4), (2, 8), (4, 3)], [1726666062000, 2024, 8, 18, 38, 3, 4, 3, 13]),
            ("woy-month-doy", [(3, 8), (7, 4), (2, 8), (6, 60)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("woy-year-doy", [(3, 8), (7, 4), (1, 2025), (6, 60)], [1740835662000, 2025, 2, 1, 9, 1, 7, 1, 13]),
            ("woy-hour-year", [(3, 8), (7, 4), (11, 5), (1, 2025)], [1739942862000, 2025, 1, 19, 8, 4, 4, 3, 5]),
            ("woy-read-month", [(3, 8), (7, 4), (-1, 0), (2, 8)], [1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("wom-read-year", [(4, 3), (7, 6), (-1, 0), (1, 2025)], [1749907662000, 2025, 5, 14, 24, 2, 7, 2, 13]),
            ("woy-dom-year-month", [(3, 8), (7, 4), (5, 20), (1, 2025), (2, 8)], [1758374862000, 2025, 8, 20, 38, 3, 7, 3, 13]),
            ("woy-doy-year-month", [(3, 8), (7, 4), (6, 61), (1, 2025), (2, 8)], [1740922062000, 2025, 2, 2, 10, 2, 1, 1, 13]),
            ("woy-month-overflow", [(3, 8), (7, 4), (2, 13)], [1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("wom-month-overflow", [(4, 3), (7, 6), (2, 13)], [1739539662000, 2025, 1, 14, 7, 3, 6, 2, 13]),
            ("woy-month-underflow", [(3, 8), (7, 4), (2, -1)], [1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("wom-month-underflow", [(4, 3), (7, 6), (2, -1)], [1702646862000, 2023, 11, 15, 50, 3, 6, 3, 13]),
            ("initial-woy-only", [(3, 8)], [1708781262000, 2024, 1, 24, 8, 4, 7, 4, 13]),
            ("initial-wom-only", [(4, 3)], [1718458062000, 2024, 5, 15, 24, 3, 7, 3, 13]),
            ("initial-ordinal-only", [(8, 3)], [1718458062000, 2024, 5, 15, 24, 3, 7, 3, 13]),
            ("initial-woy-wom", [(3, 8), (4, 3), (7, 6)], [1718371662000, 2024, 5, 14, 24, 3, 6, 2, 13]),
            ("initial-wom-woy", [(4, 3), (3, 8), (7, 4)], [1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("initial-ordinal-wom", [(8, 3), (4, 2), (7, 6)], [1717766862000, 2024, 5, 7, 23, 2, 6, 1, 13]),
            ("initial-wom-ordinal", [(4, 2), (8, 3), (7, 6)], [1718976462000, 2024, 5, 21, 25, 4, 6, 3, 13]),
            ("initial-woy-underflow", [(3, 0), (7, 2)], [1703510862000, 2023, 11, 25, 52, 5, 2, 4, 13]),
            ("initial-wom-underflow", [(4, 0), (7, 2)], [1716211662000, 2024, 4, 20, 21, 4, 2, 3, 13]),
            ("initial-ordinal-negative", [(8, -1), (7, 6)], [1719581262000, 2024, 5, 28, 26, 5, 6, 4, 13]),
            ("reactivated-woy-dom-dow-year", [(3, 8), (7, 4), (5, 20), (7, 2), (1, 2025)], [1739798862000, 2025, 1, 17, 8, 4, 2, 3, 13]),
            ("reactivated-woy-doy-dow-month", [(3, 8), (7, 4), (6, 60), (7, 2), (2, 8)], [1708349262000, 2024, 1, 19, 8, 4, 2, 3, 13]),
            ("reactivated-wom-dom-dow-year", [(4, 3), (7, 6), (5, 20), (7, 2), (1, 2025)], [1750080462000, 2025, 5, 16, 25, 3, 2, 3, 13]),
            ("reactivated-wom-doy-dow-month", [(4, 3), (7, 6), (6, 60), (7, 2), (2, 8)], [1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
            ("reactivated-ordinal-dom-dow-year", [(8, 3), (7, 6), (5, 20), (7, 2), (1, 2025)], [1750080462000, 2025, 5, 16, 25, 3, 2, 3, 13]),
            ("reactivated-ordinal-doy-dow-month", [(8, 3), (7, 6), (6, 60), (7, 2), (2, 8)], [1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
            ("reactivated-dow-dom-dow-year", [(7, 2), (5, 20), (7, 2), (1, 2025)], [1750080462000, 2025, 5, 16, 25, 3, 2, 3, 13]),
            ("reactivated-dow-doy-dow-month", [(7, 2), (6, 60), (7, 2), (2, 8)], [1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
        ]
        expectCalendarFieldWrites(cases)
    }

    @Test func actualBoundsQueriesPreservePendingDateSelection() {
        // Pinned Kotlin/JVM 2.4.20 GregorianCalendar (JDK 21.0.9), UTC/en-US.
        // -1: getTimeInMillis, -2: getActualMinimum, -3: getActualMaximum,
        // -4: get(field). Include query results before final millis and fields.
        let cases: [(String, Int, [(Int, Int)], [Int])] = [
            ("doy-2024-min-5-month", 2024, [(6, 60), (-2, 5), (2, 8)], [1, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-5-month", 2024, [(6, 60), (-3, 5), (2, 8)], [29, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-1-month", 2024, [(6, 60), (-3, 1), (2, 8)], [292278994, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-3-month", 2024, [(6, 60), (-3, 3), (2, 8)], [52, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-4-month", 2024, [(6, 60), (-3, 4), (2, 8)], [5, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-6-month", 2024, [(6, 60), (-3, 6), (2, 8)], [366, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-8-month", 2024, [(6, 60), (-3, 8), (2, 8)], [5, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-max-11-month", 2024, [(6, 60), (-3, 11), (2, 8)], [23, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2024-min-1-month", 2024, [(6, 60), (-2, 1), (2, 8)], [1, 1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-2023-min-5-month", 2023, [(6, 60), (-2, 5), (2, 8)], [1, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-5-month", 2023, [(6, 60), (-3, 5), (2, 8)], [31, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-1-month", 2023, [(6, 60), (-3, 1), (2, 8)], [292278994, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-3-month", 2023, [(6, 60), (-3, 3), (2, 8)], [52, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-4-month", 2023, [(6, 60), (-3, 4), (2, 8)], [5, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-6-month", 2023, [(6, 60), (-3, 6), (2, 8)], [365, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-8-month", 2023, [(6, 60), (-3, 8), (2, 8)], [5, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-max-11-month", 2023, [(6, 60), (-3, 11), (2, 8)], [23, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("doy-2023-min-1-month", 2023, [(6, 60), (-2, 1), (2, 8)], [1, 1677677262000, 2023, 2, 1, 9, 1, 4, 1, 13]),
            ("woy-min-year", 2024, [(3, 8), (7, 4), (-2, 5), (1, 2025)], [1, 1739971662000, 2025, 1, 19, 8, 4, 4, 3, 13]),
            ("woy-min-month", 2024, [(3, 8), (7, 4), (-2, 5), (2, 8)], [1, 1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("woy-max-year", 2024, [(3, 8), (7, 4), (-3, 5), (1, 2025)], [29, 1739971662000, 2025, 1, 19, 8, 4, 4, 3, 13]),
            ("woy-max-month", 2024, [(3, 8), (7, 4), (-3, 5), (2, 8)], [29, 1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("wom-min-year", 2024, [(4, 3), (7, 6), (-2, 5), (1, 2025)], [1, 1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("wom-min-month", 2024, [(4, 3), (7, 6), (-2, 5), (2, 8)], [1, 1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-max-year", 2024, [(4, 3), (7, 6), (-3, 5), (1, 2025)], [30, 1750426062000, 2025, 5, 20, 25, 3, 6, 3, 13]),
            ("wom-max-month", 2024, [(4, 3), (7, 6), (-3, 5), (2, 8)], [30, 1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("ordinal-min-year", 2024, [(8, -1), (7, 6), (-2, 5), (1, 2025)], [1, 1751030862000, 2025, 5, 27, 26, 4, 6, 4, 13]),
            ("ordinal-min-month", 2024, [(8, -1), (7, 6), (-2, 5), (2, 8)], [1, 1727443662000, 2024, 8, 27, 39, 4, 6, 4, 13]),
            ("ordinal-max-year", 2024, [(8, -1), (7, 6), (-3, 5), (1, 2025)], [30, 1751030862000, 2025, 5, 27, 26, 4, 6, 4, 13]),
            ("ordinal-max-month", 2024, [(8, -1), (7, 6), (-3, 5), (2, 8)], [30, 1727443662000, 2024, 8, 27, 39, 4, 6, 4, 13]),
            ("dow-min-year", 2024, [(7, 2), (-2, 5), (1, 2025)], [1, 1750080462000, 2025, 5, 16, 25, 3, 2, 3, 13]),
            ("dow-min-month", 2024, [(7, 2), (-2, 5), (2, 8)], [1, 1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
            ("dow-max-year", 2024, [(7, 2), (-3, 5), (1, 2025)], [30, 1750080462000, 2025, 5, 16, 25, 3, 2, 3, 13]),
            ("dow-max-month", 2024, [(7, 2), (-3, 5), (2, 8)], [30, 1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
            ("doy-no-query-month", 2024, [(6, 60), (2, 8)], [1709213262000, 2024, 1, 29, 9, 5, 5, 5, 13]),
            ("doy-query-read-time-month", 2024, [(6, 60), (-3, 5), (-1, 0), (2, 8)], [29, 1709213262000, 1727616462000, 2024, 8, 29, 40, 5, 1, 5, 13]),
            ("doy-query-read-field-month", 2024, [(6, 60), (-3, 5), (-4, 5), (2, 8)], [29, 29, 1727616462000, 2024, 8, 29, 40, 5, 1, 5, 13]),
            ("woy-no-query-month", 2024, [(3, 8), (7, 4), (2, 8)], [1708522062000, 2024, 1, 21, 8, 4, 4, 3, 13]),
            ("woy-query-read-time-month", 2024, [(3, 8), (7, 4), (-3, 5), (-1, 0), (2, 8)], [29, 1708522062000, 1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("woy-query-read-field-month", 2024, [(3, 8), (7, 4), (-3, 5), (-4, 5), (2, 8)], [29, 21, 1726925262000, 2024, 8, 21, 38, 3, 7, 3, 13]),
            ("wom-no-query-month", 2024, [(4, 3), (7, 6), (2, 8)], [1726838862000, 2024, 8, 20, 38, 3, 6, 3, 13]),
            ("wom-query-read-time-month", 2024, [(4, 3), (7, 6), (-3, 5), (-1, 0), (2, 8)], [30, 1718371662000, 1726320462000, 2024, 8, 14, 37, 2, 7, 2, 13]),
            ("wom-query-read-field-month", 2024, [(4, 3), (7, 6), (-3, 5), (-4, 5), (2, 8)], [30, 14, 1726320462000, 2024, 8, 14, 37, 2, 7, 2, 13]),
            ("ordinal-no-query-month", 2024, [(8, -1), (7, 6), (2, 8)], [1727443662000, 2024, 8, 27, 39, 4, 6, 4, 13]),
            ("ordinal-query-read-time-month", 2024, [(8, -1), (7, 6), (-3, 5), (-1, 0), (2, 8)], [30, 1719581262000, 1727530062000, 2024, 8, 28, 39, 4, 7, 4, 13]),
            ("ordinal-query-read-field-month", 2024, [(8, -1), (7, 6), (-3, 5), (-4, 5), (2, 8)], [30, 28, 1727530062000, 2024, 8, 28, 39, 4, 7, 4, 13]),
            ("dow-no-query-month", 2024, [(7, 2), (2, 8)], [1726493262000, 2024, 8, 16, 38, 3, 2, 3, 13]),
            ("dow-query-read-time-month", 2024, [(7, 2), (-3, 5), (-1, 0), (2, 8)], [30, 1718026062000, 1725974862000, 2024, 8, 10, 37, 2, 3, 2, 13]),
            ("dow-query-read-field-month", 2024, [(7, 2), (-3, 5), (-4, 5), (2, 8)], [30, 10, 1725974862000, 2024, 8, 10, 37, 2, 3, 2, 13]),
        ]
        let previousLocale = __kk_locale_get_default()
        __kk_locale_set_default(__kk_locale_for_language_tag(runtimeMakeStringRaw("en-US")))
        defer { __kk_locale_set_default(previousLocale) }
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        for (name, year, writes, expected) in cases {
            let calendar = __kk_calendar_create_fields(zone, year, 5, 15, 13, 27, 42)
            var actual: [Int] = []
            for (field, value) in writes {
                switch field {
                case -1: actual.append(__kk_calendar_get_time_in_millis(calendar))
                case -2: actual.append(__kk_calendar_get_actual_minimum(calendar, value))
                case -3: actual.append(__kk_calendar_get_actual_maximum(calendar, value))
                case -4: actual.append(__kk_calendar_get_field(calendar, value))
                default: __kk_calendar_set_field(calendar, field, value)
                }
            }
            actual.append(__kk_calendar_get_time_in_millis(calendar))
            actual += [1, 2, 5, 3, 4, 7, 8, 11].map { __kk_calendar_get_field(calendar, $0) }
            #expect(actual == expected, "\(name)")
        }
    }

    private func expectCalendarFieldWrites(_ cases: [(String, [(Int, Int)], [Int])]) {
        let previousLocale = __kk_locale_get_default()
        __kk_locale_set_default(__kk_locale_for_language_tag(runtimeMakeStringRaw("en-US")))
        defer { __kk_locale_set_default(previousLocale) }
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        // Pinned Kotlin/JVM 2.4.20 GregorianCalendar, UTC/en-US.
        // -1 is a read which materializes the pending fields before following writes.
        for (name, writes, expected) in cases {
            let calendar = __kk_calendar_create_fields(zone, 2024, 5, 15, 13, 27, 42)
            for (field, value) in writes {
                if field == -1 { _ = __kk_calendar_get_time_in_millis(calendar) }
                else { __kk_calendar_set_field(calendar, field, value) }
            }
            let actual = [__kk_calendar_get_time_in_millis(calendar)] + [1, 2, 5, 3, 4, 7, 8, 11].map {
                __kk_calendar_get_field(calendar, $0)
            }
            #expect(actual == expected, "\(name)")
        }
    }

    @Test func consecutiveWeekFieldsPreserveGroupAndWeekday() {
        let previousLocale = __kk_locale_get_default()
        __kk_locale_set_default(__kk_locale_for_language_tag(runtimeMakeStringRaw("en-US")))
        defer { __kk_locale_set_default(previousLocale) }
        let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw("UTC"))
        let cases: [([(Int, Int)], [Int])] = [
            ([(3, 10), (7, 2)], [1_709_558_862_000, 2024, 2, 4, 10, 2, 2, 1]),
            ([(4, 3), (7, 6)], [1_718_371_662_000, 2024, 5, 14, 24, 3, 6, 2]),
            ([(8, 2), (7, 4)], [1_718_198_862_000, 2024, 5, 12, 24, 3, 4, 2]),
            ([(7, 2)], [1_718_026_062_000, 2024, 5, 10, 24, 3, 2, 2]),
            ([(3, 52), (7, 7), (3, 1)], [1_704_547_662_000, 2024, 0, 6, 1, 1, 7, 1]),
            ([(4, 1), (8, 3), (7, 2)], [1_718_630_862_000, 2024, 5, 17, 25, 4, 2, 3]),
            ([(8, 3), (3, 7), (7, 4)], [1_707_917_262_000, 2024, 1, 14, 7, 3, 4, 2]),
        ]
        func values(_ calendar: Int) -> [Int] {
            [__kk_calendar_get_time_in_millis(calendar)] + [1, 2, 5, 3, 4, 7, 8].map {
                __kk_calendar_get_field(calendar, $0)
            }
        }
        // Kotlin/JVM 2.4.20 GregorianCalendar UTC/en-US oracle, no reads between writes.
        for (writes, expected) in cases {
            let calendar = __kk_calendar_create_fields(zone, 2024, 5, 15, 13, 27, 42)
            for (field, value) in writes { __kk_calendar_set_field(calendar, field, value) }
            #expect(values(calendar) == expected)
        }
        let calendar = __kk_calendar_create_fields(zone, 2024, 5, 15, 13, 27, 42)
        __kk_calendar_set_week_date(calendar, 2025, 1, 2)
        #expect(values(calendar) == [1_735_565_262_000, 2024, 11, 30, 1, 5, 2, 5])
    }

    @Test func missingWeekSnapshotKeepsOriginalComponentFallback() {
        var nativeCalendar = Foundation.Calendar(identifier: .gregorian)
        nativeCalendar.locale = Locale(identifier: "en_US")
        nativeCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let cases: [(Int, Int, Int)] = [
            (3, 10, 1_709_990_862_000), (4, 3, 1_718_458_062_000),
            (8, 2, 1_717_853_262_000), (7, 2, 1_718_026_062_000),
        ]
        for (field, value, expected) in cases {
            let box = RuntimeCalendarBox(calendar: nativeCalendar, date: Date(timeIntervalSince1970: 1_718_458_062))
            #expect(box.weekSnapshot == nil)
            let raw = registerRuntimeObject(box)
            __kk_calendar_set_field(raw, field, value)
            #expect(__kk_calendar_get_time_in_millis(raw) == expected)
        }
    }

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

#if canImport(Testing)

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeDateTimeZoneIdentifierTests {
    @Test
    func customGMTIdentifiersFollowJavaGrammar() {
        // Fixed stock Kotlin/JDK custom-ID normalization and offset examples.
        let cases: [(String, String, Int)] = [
            ("GMT+9", "GMT+09:00", 32_400_000),
            ("GMT+09", "GMT+09:00", 32_400_000),
            ("GMT+0900", "GMT+09:00", 32_400_000),
            ("GMT+9:03", "GMT+09:03", 32_580_000),
            ("GMT-03:30", "GMT-03:30", -12_600_000),
            ("GMT+001", "GMT+00:01", 60_000),
            ("GMT+123", "GMT+01:23", 4_980_000),
            ("GMT+0123", "GMT+01:23", 4_980_000),
            ("GMT-0000", "GMT-00:00", 0),
            ("GMT+18:00", "GMT+18:00", 64_800_000),
            ("GMT-18:00", "GMT-18:00", -64_800_000),
            ("GMT+1:2", "GMT", 0),
            ("GMT+9:60", "GMT", 0),
            ("GMT+00000", "GMT", 0),
            ("GMT+24:00", "GMT", 0),
            ("gmt+9", "GMT", 0),
            ("UTC+09:00", "GMT", 0),
            ("GMT+０９", "GMT", 0),
            ("Bad/Zone", "GMT", 0),
            ("UTC", "UTC", 0),
        ]
        for (input, expectedID, offset) in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(input))
            #expect(runtimeStringFromRaw(__kk_time_zone_get_id(zone)) == expectedID)
            #expect(__kk_time_zone_get_raw_offset(zone) == offset)
            #expect(__kk_time_zone_get_offset(zone, 0) == offset)
            #expect(__kk_time_zone_get_offset(zone, 1_782_864_000_000) == offset)
        }
    }
}

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeDateTimeZoneOffsetTests {
    @Test
    func timeZoneRawOffsetUsesCurrentStandardOffset() throws {
        for identifier in ["UTC", "Asia/Almaty", "Asia/Qostanay", "Africa/Casablanca", "Asia/Amman", "America/New_York"] {
            let native = try #require(TimeZone(identifier: identifier))
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
            let now = Date()
            let standard = native.secondsFromGMT(for: now) * 1_000
                - Int(native.daylightSavingTimeOffset(for: now) * 1_000)
            #expect(__kk_time_zone_get_raw_offset(zone) == standard)
        }
    }

    @Test
    func calendarOffsetFieldsUseTheCalendarDate() {
        // Fixed historical Java Calendar oracle: Almaty changed its standard
        // offset from GMT+6 to GMT+5 in 2024; Morocco's Ramadan DST and New
        // York's summer saving must not be inferred from January/July 2020.
        let cases: [(String, Int, Int, Int)] = [
            ("Asia/Almaty", 1_579_046_400_000, 21_600_000, 0),
            ("Asia/Almaty", 1_740_787_200_000, 18_000_000, 0),
            ("Africa/Casablanca", 1_579_046_400_000, 0, 3_600_000),
            ("Africa/Casablanca", 1_588_550_400_000, 0, 0),
            ("America/New_York", 1_579_046_400_000, -18_000_000, 0),
            ("America/New_York", 1_594_771_200_000, -18_000_000, 3_600_000),
            ("Australia/Lord_Howe", 1_579_046_400_000, 37_800_000, 1_800_000),
            ("Australia/Lord_Howe", 1_594_771_200_000, 37_800_000, 0),
        ]
        for (identifier, millis, standard, daylight) in cases {
            let zone = __kk_time_zone_get_time_zone(runtimeMakeStringRaw(identifier))
            let calendar = __kk_calendar_create(zone)
            __kk_calendar_set_time_in_millis(calendar, millis)
            #expect(__kk_calendar_get_field(calendar, 15) == standard)
            #expect(__kk_calendar_get_field(calendar, 16) == daylight)
            #expect(__kk_time_zone_get_offset(zone, millis) == standard + daylight)
        }
    }
}
#endif

#if canImport(Testing)

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeStringDateFormatMillisecondTests {
    @Test
    func simpleDateFormatParsePreservesIntegralMilliseconds() {
        let pattern = runtimeMakeStringRaw("yyyy-MM-dd'T'HH:mm:ss.SSSXXX")
        let cases: [(String, Int)] = [
            ("1969-12-31T23:59:59.001Z", -999),
            ("1969-12-31T23:59:59.003+09:00", -32_400_997),
            ("1970-01-01T00:00:00.001Z", 1),
            ("1970-01-01T00:00:00.502Z", 502),
            ("2024-01-01T00:00:00.999Z", 1_704_067_200_999),
            ("2024-06-15T13:27:42.507-05:00", 1_718_476_062_507),
        ]
        for (source, expected) in cases {
            #expect(kk_simple_date_format_parse(pattern, runtimeMakeStringRaw(source)) == expected)
        }
    }
}
#endif
