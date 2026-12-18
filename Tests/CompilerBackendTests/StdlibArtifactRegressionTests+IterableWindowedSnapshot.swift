@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testIterableWindowedCopiesWindowsAndReadsSourceOnce() throws {
        let source = try CompilerTestSupport.diffCaseSource("iterable_windowed_snapshot.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("iterable_windowed_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "IterableWindowedSnapshot",
                expected: expected,
                expectEmptyStderr: true,
                includeStdlib: path == nil,
                stdlibLibraryPath: path,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}
