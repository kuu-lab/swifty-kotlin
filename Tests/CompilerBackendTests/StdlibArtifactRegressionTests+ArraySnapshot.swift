@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testReferenceArrayToListCopiesWhileAsListAliases() throws {
        let source = try diffCaseSource("reference_array_tolist_snapshot.kt", file: #filePath)
        let expected = try diffCaseSource("reference_array_tolist_snapshot.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()

        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "ReferenceArraySnapshot",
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
