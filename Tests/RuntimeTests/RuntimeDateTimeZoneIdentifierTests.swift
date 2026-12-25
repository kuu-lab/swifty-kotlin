#if canImport(Testing)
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
#endif
