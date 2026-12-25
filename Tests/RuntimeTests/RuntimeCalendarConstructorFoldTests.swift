#if canImport(Testing)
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
#endif
