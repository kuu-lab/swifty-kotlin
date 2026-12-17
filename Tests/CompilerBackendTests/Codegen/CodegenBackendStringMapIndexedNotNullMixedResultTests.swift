@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendStringMapIndexedNotNullMixedResultTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test
    func preservesMixedResultValuesAndRuntimeTypes() throws {
        let optLevel = try #require(OptimizationLevel(rawValue: 0))
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/string_map_indexed_not_null_mixed_char_int.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "StringMapIndexedNotNullMixedResult",
            expected: "7, 6\n7, 6\ntrue\ntrue\ntrue\ntrue\n7\n6\n7\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func unchangedUpstreamDay01MatchesSamples() throws {
        let optLevel = try #require(OptimizationLevel(rawValue: 0))
        let fixture = repoRoot.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/aoc-day01")
        let inputs = ["Day01.kt", "Main.kt"].map { fixture.appendingPathComponent($0).path }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: output) }
        var options = makeTestOptions(
            moduleName: "UpstreamDay01",
            inputs: inputs,
            outputPath: output,
            emit: .executable,
            allowDefaultStdlibLibrary: true
        )
        options.optLevel = optLevel
        let compilation = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(compilation)
        let result = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
        #expect(result.stdout == "142\n281\n")
        #expect(result.stderr.isEmpty)
    }
}
