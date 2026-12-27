#if canImport(Testing)
import Testing
@testable import Runtime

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
