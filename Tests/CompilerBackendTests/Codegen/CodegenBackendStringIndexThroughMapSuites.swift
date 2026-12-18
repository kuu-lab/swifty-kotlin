@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendStringIndexOutOfBoundsExceptionTests {
    @Test(arguments: [false, true])
    func testCatchConstructionThrowAndErasedTypeChecks(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
        let source = """
        fun main() {
            println(try { "abc"[5] } catch (e: StringIndexOutOfBoundsException) { "SIOOBE" })
            println(StringIndexOutOfBoundsException("x"))
            val e = try { "abc"[5]; null } catch (x: IndexOutOfBoundsException) { x }
            println(e is StringIndexOutOfBoundsException)

            val erased: Any = StringIndexOutOfBoundsException("typed")
            println(erased is StringIndexOutOfBoundsException)
            println(erased is IndexOutOfBoundsException)
            println(erased is ArrayIndexOutOfBoundsException)
            val sibling: Any = ArrayIndexOutOfBoundsException("array")
            println(sibling is StringIndexOutOfBoundsException)

            try {
                throw StringIndexOutOfBoundsException("thrown")
            } catch (e: StringIndexOutOfBoundsException) {
                println(e.message)
            }
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "StringIndexOutOfBoundsExceptionRegression",
            expected: """
            SIOOBE
            java.lang.StringIndexOutOfBoundsException: x
            true
            true
            true
            false
            false
            thrown
            """ + "\n",
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}

@Suite
struct CodegenBackendStringMapIndexedNotNullMixedResultTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test(arguments: [false, true])
    func preservesMixedResultValuesAndRuntimeTypes(allowDefaultStdlibLibrary: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/string_map_indexed_not_null_mixed_char_int.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "StringMapIndexedNotNullMixedResult",
            expected: "7, 6\n7, 6\ntrue\ntrue\ntrue\ntrue\n7\n6\n7\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [false, true])
    func unchangedUpstreamDay01MatchesSamples(allowDefaultStdlibLibrary: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let fixture = repoRoot.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/aoc-day01")
        let inputs = ["Day01.kt", "Main.kt"].map { fixture.appendingPathComponent($0).path }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: output) }
        var options = makeTestOptions(
            moduleName: "UpstreamDay01",
            inputs: inputs,
            outputPath: output,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        options.optLevel = optLevel
        let compilation = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(compilation)
        let result = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
        #expect(result.stdout == "142\n281\n")
        #expect(result.stderr.isEmpty)
    }
}
