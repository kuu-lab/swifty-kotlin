@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testReferenceArrayFirstNotNullOfOrNullShortCircuits() throws {
        let source = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null.kt", file: #filePath)
        let expected = try CompilerTestSupport.diffCaseSource("reference_array_first_not_null.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for path in [nil, artifactPath] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "ArrayFirstNotNull",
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
