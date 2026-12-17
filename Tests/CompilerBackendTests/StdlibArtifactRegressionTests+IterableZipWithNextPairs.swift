@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testIterableZipWithNextPairsReadSourceOnceInOrder() throws {
        let source = try CompilerTestSupport.diffCaseSource("iterable_zip_with_next_pairs.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("iterable_zip_with_next_pairs.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "IterableZipWithNextPairs",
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
