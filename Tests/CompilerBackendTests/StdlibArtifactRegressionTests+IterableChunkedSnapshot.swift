@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testIterableChunkedCopiesEachChunkAndReadsSourceOnce() throws {
        let source = try CompilerTestSupport.diffCaseSource("iterable_chunked_snapshot.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("iterable_chunked_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "IterableChunkedSnapshot",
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
