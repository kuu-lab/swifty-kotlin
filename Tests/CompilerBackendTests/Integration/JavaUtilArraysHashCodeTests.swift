@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct JavaUtilArraysHashCodeTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func fixture(_ name: String) -> URL {
        repository
            .appendingPathComponent("Tests/CompilerBackendTests/Fixtures/KUU-2388")
            .appendingPathComponent(name)
    }

    private func compileAndRun(
        _ inputNames: [String],
        expectedOutput: String,
        moduleName: String,
        fromSource: Bool,
        optimization: Int
    ) throws {
        let stdlibArtifact = fromSource ? nil : try StdlibArtifactRegressionTests.buildStdlibArtifact()
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: output) }

        let options = CompilerOptions(
            moduleName: moduleName,
            inputs: inputNames.map { fixture($0).path },
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: fromSource,
            stdlibLibraryPath: stdlibArtifact,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: moduleName)

        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "Execution failed: \(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }

    @Test
    func pinnedKotlinDataClassArrayHashCodeTestPassesFromSource() throws {
        try compileAndRun(
            ["array.kt", "array_main.kt"],
            expectedOutput: "OK",
            moduleName: "KUU2388PinnedArrayHashCode",
            fromSource: true,
            optimization: 0
        )
    }

    @Test
    func pinnedKotlinDataClassArrayHashCodeTestPassesFromFreshArtifact() throws {
        try compileAndRun(
            ["array.kt", "array_main.kt"],
            expectedOutput: "OK",
            moduleName: "KUU2388PinnedArrayHashCode",
            fromSource: false,
            optimization: 0
        )
    }

    @Test
    func minimalFullyQualifiedReproductionPassesFromSource() throws {
        try compileAndRun(
            ["hashcode_minimal.kt"],
            expectedOutput: "OK",
            moduleName: "KUU2388MinimalArrayHashCode",
            fromSource: true,
            optimization: 0
        )
    }

    @Test
    func minimalFullyQualifiedReproductionPassesFromFreshArtifact() throws {
        try compileAndRun(
            ["hashcode_minimal.kt"],
            expectedOutput: "OK",
            moduleName: "KUU2388MinimalArrayHashCode",
            fromSource: false,
            optimization: 0
        )
    }

    @Test
    func fullyQualifiedAndStaticImportCallsMatchJvmHashesFromSource() throws {
        try compileAndRun(
            ["hashcode_contracts.kt"],
            expectedOutput: "1\n1\n32\n32\n30817\n30817\n28891\n28891\n0\n0\nfill:OK\n",
            moduleName: "KUU2388ArrayHashCodeContracts",
            fromSource: true,
            optimization: 0
        )
    }

    @Test
    func fullyQualifiedAndStaticImportCallsMatchJvmHashesFromFreshArtifact() throws {
        try compileAndRun(
            ["hashcode_contracts.kt"],
            expectedOutput: "1\n1\n32\n32\n30817\n30817\n28891\n28891\n0\n0\nfill:OK\n",
            moduleName: "KUU2388ArrayHashCodeContracts",
            fromSource: false,
            optimization: 0
        )
    }

    @Test
    func unsupportedLongArrayOverloadRemainsUnresolved() throws {
        let stdlibArtifact = try StdlibArtifactRegressionTests.buildStdlibArtifact()
        let source = "fun main() { java.util.Arrays.hashCode(longArrayOf(1L)) }"
        try withTemporaryFile(contents: source) { input in
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "KUU2388UnsupportedArrayHashCode",
                inputs: [input],
                outputPath: FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path,
                emit: .executable,
                target: defaultTargetTriple(),
                includeStdlib: false,
                stdlibLibraryPath: stdlibArtifact,
                allowDefaultStdlibLibrary: false
            ))
            #expect(result.exitCode != 0)
            #expect(result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }
}
