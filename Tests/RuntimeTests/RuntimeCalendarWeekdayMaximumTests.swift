#if canImport(Testing)
@testable import Runtime
import Testing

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
#endif
