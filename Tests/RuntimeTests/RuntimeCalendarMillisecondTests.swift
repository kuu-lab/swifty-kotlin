#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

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
