#if canImport(Testing)
@testable import Runtime
import Testing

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
#endif
