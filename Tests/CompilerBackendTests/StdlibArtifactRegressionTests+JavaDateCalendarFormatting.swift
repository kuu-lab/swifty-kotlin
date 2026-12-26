@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testCalendarFieldBoundsSurface() throws {
        let optLevel: OptimizationLevel = .O0
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("java_util_calendar_field_bounds.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "JavaUtilCalendarFieldBounds",
            expected: """
            f=0 min=0 max=1 gmin=0 lmax=1
            f=1 min=1 max=292278994 gmin=1 lmax=292269054
            f=2 min=0 max=11 gmin=0 lmax=11
            f=3 min=1 max=53 gmin=1 lmax=50
            f=4 min=0 max=6 gmin=0 lmax=3
            f=5 min=1 max=31 gmin=1 lmax=28
            f=6 min=1 max=366 gmin=1 lmax=355
            f=7 min=1 max=7 gmin=1 lmax=7
            f=8 min=1 max=6 gmin=1 lmax=3
            f=9 min=0 max=1 gmin=0 lmax=1
            f=10 min=0 max=11 gmin=0 lmax=11
            f=11 min=0 max=23 gmin=0 lmax=23
            f=12 min=0 max=59 gmin=0 lmax=59
            f=13 min=0 max=59 gmin=0 lmax=59
            f=14 min=0 max=999 gmin=0 lmax=999
            f=15 min=-46800000 max=50400000 gmin=-46800000 lmax=50400000
            f=16 min=0 max=7200000 gmin=0 lmax=1200000
            1969-04-01 f=0 amin=0 amax=1
            1969-04-01 f=1 amin=1 amax=292278994
            1969-04-01 f=2 amin=0 amax=11
            1969-04-01 f=3 amin=1 amax=52
            1969-04-01 f=4 amin=0 amax=5
            1969-04-01 f=5 amin=1 amax=30
            1969-04-01 f=6 amin=1 amax=365
            1969-04-01 f=7 amin=1 amax=7
            1969-04-01 f=8 amin=1 amax=5
            1969-04-01 f=9 amin=0 amax=1
            1969-04-01 f=10 amin=0 amax=11
            1969-04-01 f=11 amin=0 amax=23
            1969-04-01 f=12 amin=0 amax=59
            1969-04-01 f=13 amin=0 amax=59
            1969-04-01 f=14 amin=0 amax=999
            1969-04-01 f=15 amin=-46800000 amax=50400000
            1969-04-01 f=16 amin=0 amax=7200000
            2024-02-15 f=0 amin=0 amax=1
            2024-02-15 f=1 amin=1 amax=292278994
            2024-02-15 f=2 amin=0 amax=11
            2024-02-15 f=3 amin=1 amax=52
            2024-02-15 f=4 amin=0 amax=5
            2024-02-15 f=5 amin=1 amax=29
            2024-02-15 f=6 amin=1 amax=366
            2024-02-15 f=7 amin=1 amax=7
            2024-02-15 f=8 amin=1 amax=5
            2024-02-15 f=9 amin=0 amax=1
            2024-02-15 f=10 amin=0 amax=11
            2024-02-15 f=11 amin=0 amax=23
            2024-02-15 f=12 amin=0 amax=59
            2024-02-15 f=13 amin=0 amax=59
            2024-02-15 f=14 amin=0 amax=999
            2024-02-15 f=15 amin=-46800000 amax=50400000
            2024-02-15 f=16 amin=0 amax=7200000
            2023-02-15 f=0 amin=0 amax=1
            2023-02-15 f=1 amin=1 amax=292278994
            2023-02-15 f=2 amin=0 amax=11
            2023-02-15 f=3 amin=1 amax=52
            2023-02-15 f=4 amin=0 amax=5
            2023-02-15 f=5 amin=1 amax=28
            2023-02-15 f=6 amin=1 amax=365
            2023-02-15 f=7 amin=1 amax=7
            2023-02-15 f=8 amin=1 amax=4
            2023-02-15 f=9 amin=0 amax=1
            2023-02-15 f=10 amin=0 amax=11
            2023-02-15 f=11 amin=0 amax=23
            2023-02-15 f=12 amin=0 amax=59
            2023-02-15 f=13 amin=0 amax=59
            2023-02-15 f=14 amin=0 amax=999
            2023-02-15 f=15 amin=-46800000 amax=50400000
            2023-02-15 f=16 amin=0 amax=7200000
            2022-01-15 f=0 amin=0 amax=1
            2022-01-15 f=1 amin=1 amax=292278994
            2022-01-15 f=2 amin=0 amax=11
            2022-01-15 f=3 amin=1 amax=53
            2022-01-15 f=4 amin=0 amax=6
            2022-01-15 f=5 amin=1 amax=31
            2022-01-15 f=6 amin=1 amax=365
            2022-01-15 f=7 amin=1 amax=7
            2022-01-15 f=8 amin=1 amax=5
            2022-01-15 f=9 amin=0 amax=1
            2022-01-15 f=10 amin=0 amax=11
            2022-01-15 f=11 amin=0 amax=23
            2022-01-15 f=12 amin=0 amax=59
            2022-01-15 f=13 amin=0 amax=59
            2022-01-15 f=14 amin=0 amax=999
            2022-01-15 f=15 amin=-46800000 amax=50400000
            2022-01-15 f=16 amin=0 amax=7200000
            2023-12-31 f=0 amin=0 amax=1
            2023-12-31 f=1 amin=1 amax=292278993
            2023-12-31 f=2 amin=0 amax=11
            2023-12-31 f=3 amin=1 amax=52
            2023-12-31 f=4 amin=0 amax=6
            2023-12-31 f=5 amin=1 amax=31
            2023-12-31 f=6 amin=1 amax=365
            2023-12-31 f=7 amin=1 amax=7
            2023-12-31 f=8 amin=1 amax=5
            2023-12-31 f=9 amin=0 amax=1
            2023-12-31 f=10 amin=0 amax=11
            2023-12-31 f=11 amin=0 amax=23
            2023-12-31 f=12 amin=0 amax=59
            2023-12-31 f=13 amin=0 amax=59
            2023-12-31 f=14 amin=0 amax=999
            2023-12-31 f=15 amin=-46800000 amax=50400000
            2023-12-31 f=16 amin=0 amax=7200000
            2024-12-31 f=0 amin=0 amax=1
            2024-12-31 f=1 amin=1 amax=292278993
            2024-12-31 f=2 amin=0 amax=11
            2024-12-31 f=3 amin=1 amax=52
            2024-12-31 f=4 amin=0 amax=5
            2024-12-31 f=5 amin=1 amax=31
            2024-12-31 f=6 amin=1 amax=366
            2024-12-31 f=7 amin=1 amax=7
            2024-12-31 f=8 amin=1 amax=5
            2024-12-31 f=9 amin=0 amax=1
            2024-12-31 f=10 amin=0 amax=11
            2024-12-31 f=11 amin=0 amax=23
            2024-12-31 f=12 amin=0 amax=59
            2024-12-31 f=13 amin=0 amax=59
            2024-12-31 f=14 amin=0 amax=999
            2024-12-31 f=15 amin=-46800000 amax=50400000
            2024-12-31 f=16 amin=0 amax=7200000
            dim=30 offs+dim=37

            """,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testLocaleCalendarAndTimeZoneSurface() throws {
        let optLevel: OptimizationLevel = .O0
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
        let optLevel: OptimizationLevel = .O0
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

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaUtilDateIdentityThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let javaDateSurface = """
        import java.util.Date

        fun identity(date: Date): Date = date
        fun qualifiedIdentity(date: java.util.Date): java.util.Date = identity(date)
        fun main() {}
        """
        let localDateControl = """
        class Date
        fun identity(date: Date): Date = date
        fun main() {}
        """
        let dateFacadePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CompilerCore/Stdlib/java/util/Date.kt").path
        #expect(FileManager.default.fileExists(atPath: dateFacadePath))

        func makeContext(
            inputs: [String],
            moduleName: String,
            emit: EmitMode,
            outputPath: String,
            optLevel: OptimizationLevel,
            searchPaths: [String] = [],
            stdlibLibraryPath: String? = nil
        ) -> CompilationContext {
            let options = CompilerOptions(
                moduleName: moduleName,
                inputs: inputs,
                outputPath: outputPath,
                emit: emit,
                searchPaths: searchPaths,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: false,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            )
            return CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
        }

        let libraryBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let libraryPath = libraryBase + ".kklib"
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        let dateLibrary = makeContext(
            inputs: [dateFacadePath],
            moduleName: "JavaUtilDateSurfaceLibrary",
            emit: .library,
            outputPath: libraryBase,
            optLevel: .O0
        )
        try CompilerTestSupport.runToKIR(dateLibrary)
        try LoweringPhase().run(dateLibrary)
        try assertNoDiagnosticErrors(dateLibrary)
        try CodegenPhase().run(dateLibrary)
        #expect(FileManager.default.fileExists(atPath: libraryPath + "/metadata.bin"))

        try withTemporaryFile(contents: javaDateSurface) { input in
            let output = input + ".source"
            let context = makeContext(
                inputs: [dateFacadePath, input],
                moduleName: "JavaUtilDateSourceSurface",
                emit: .kirDump,
                outputPath: output,
                optLevel: OptimizationLevel.O0,
                stdlibLibraryPath: nil
            )
            try CompilerTestSupport.runToKIR(context)
            try LoweringPhase().run(context)
            try assertNoDiagnosticErrors(context)
        }

        try withTemporaryFile(contents: javaDateSurface) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = makeContext(
                inputs: [input],
                moduleName: "JavaUtilDateArtifactSurface",
                emit: .executable,
                outputPath: output,
                optLevel: OptimizationLevel.O0,
                searchPaths: [libraryPath]
            )
            try CompilerTestSupport.runToKIR(context)
            try LoweringPhase().run(context)
            try assertNoDiagnosticErrors(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)
            #expect(FileManager.default.fileExists(atPath: output))
        }

        try withTemporaryFile(contents: localDateControl) { input in
            let output = input + ".local"
            let context = makeContext(
                inputs: [input],
                moduleName: "JavaUtilDateLocalControl",
                emit: .kirDump,
                outputPath: output,
                optLevel: .O0,
                stdlibLibraryPath: nil
            )
            try CompilerTestSupport.runToKIR(context)
            try LoweringPhase().run(context)
            try assertNoDiagnosticErrors(context)
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testSimpleDateFormatSurfaceThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let artifact = try Self.buildStdlibArtifact()
        let forgeSurface = """
        import java.text.SimpleDateFormat
        import java.util.Date

        fun toDate(style: String = "EEE, dd MMM yyyy HH:mm:ss zzz"): (String) -> Date = {
            val formatter = SimpleDateFormat(style)
            formatter.parse(it)
        }

        fun formatter(style: String): SimpleDateFormat = SimpleDateFormat(style)
        fun parse(style: String, input: String): Date = SimpleDateFormat(style).parse(input)
        fun main() {
            parse("yyyy-MM-dd", "2020-01-02")
            toDate()("2020-01-02")
        }
        """
        let localControl = """
        class LocalDate(val input: String)
        class SimpleDateFormat(val pattern: String) {
            fun parse(input: String): LocalDate = LocalDate(input)
        }
        fun formatter(style: String): SimpleDateFormat = SimpleDateFormat(style)
        fun parse(style: String, input: String): LocalDate = SimpleDateFormat(style).parse(input)
        fun main() { parse("yyyy-MM-dd", "2020-01-02") }
        """

        try withTemporaryFile(contents: forgeSurface) { input in
            let output = input + ".source"
            defer { try? FileManager.default.removeItem(atPath: output + ".kir") }
            let context = try runCodegenPipeline(
                inputPath: input,
                moduleName: "SimpleDateFormatSourceSurface",
                emit: .kirDump,
                outputPath: output,
                optLevel: OptimizationLevel.O0,
                allowDefaultStdlibLibrary: false
            )
            try assertNoDiagnosticErrors(context)
        }

        try withTemporaryFile(contents: forgeSurface) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = try runCodegenPipeline(
                inputPath: input,
                moduleName: "SimpleDateFormatArtifactSurface",
                outputPath: output,
                optLevel: OptimizationLevel.O0,
                allowDefaultStdlibLibrary: true,
                stdlibLibraryPath: artifact
            )
            try assertNoDiagnosticErrors(context)
            try LinkPhase().run(context)
            #expect(FileManager.default.fileExists(atPath: output))
        }

        try withTemporaryFile(contents: localControl) { input in
            let output = input + ".local"
            defer { try? FileManager.default.removeItem(atPath: output + ".kir") }
            let context = try runCodegenPipeline(
                inputPath: input,
                moduleName: "SimpleDateFormatLocalControl",
                emit: .kirDump,
                outputPath: output,
                allowDefaultStdlibLibrary: false
            )
            try assertNoDiagnosticErrors(context)
        }
    }
}
