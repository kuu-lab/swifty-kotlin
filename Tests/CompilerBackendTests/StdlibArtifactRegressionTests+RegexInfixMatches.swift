@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testRegexInfixMatchesThroughSourceAndFreshArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("regex_infix_matches.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: """
            true
            false
            true
            match
            true
            true
            1
            3
            5

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }
}
