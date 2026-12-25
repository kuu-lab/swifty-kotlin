#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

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
