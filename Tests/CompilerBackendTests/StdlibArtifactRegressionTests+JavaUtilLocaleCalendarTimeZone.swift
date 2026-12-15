@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testLocaleCalendarAndTimeZoneSurface(optimize: Bool) throws {
        let optLevel: OptimizationLevel = optimize ? .O2 : .O0
        let source = try diffCaseSource("java_util_locale_calendar_timezone.kt", file: #filePath)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "JavaUtilLocaleCalendarTimeZone",
            optLevel: optLevel
        )
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
        en_US
        ja_JP
        en
        ja_JP
        ja-JP
        en
        US
        English (United States)
        1,234.50
        true
        UTC
        0
        1970
        0
        1
        5
        UTC
        86400000

        """)
    }

    @Test(arguments: [false, true])
    func testCalendarTimeZonePropertySurface(optimize: Bool) throws {
        let optLevel: OptimizationLevel = optimize ? .O2 : .O0
        let source = try diffCaseSource("java_util_calendar_timezone_property.kt", file: #filePath)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "JavaUtilCalendarTimeZoneProperty",
            optLevel: optLevel
        )
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
        true
        false
        false
        6
        1
        7
        0
        11
        7
        14
        MST
        -25200000
        -25200000
        MST
        MST
        UTC
        1970
        0
        1
        5
        UTC

        """)
    }
}
