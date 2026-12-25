#if canImport(Testing)
@testable import Runtime
import Testing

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
#endif
