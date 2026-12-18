@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testLocaleCalendarAndTimeZoneSurface() throws {
        let optimize = TestOptimization.defaultLevel == .O2
        let optLevel: OptimizationLevel = optimize ? .O2 : .O0
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_locale_calendar_timezone.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "JavaUtilLocaleCalendarTimeZone",
            expected: """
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

            """,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testCalendarTimeZonePropertySurface() throws {
        let optimize = TestOptimization.defaultLevel == .O2
        let optLevel: OptimizationLevel = optimize ? .O2 : .O0
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_calendar_timezone_property.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "JavaUtilCalendarTimeZoneProperty",
            expected: """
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

            """,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
