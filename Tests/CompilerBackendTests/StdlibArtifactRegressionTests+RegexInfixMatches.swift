@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testRegexInfixMatchesThroughSourceAndFreshArtifact(fromSource: Bool) throws {
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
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
            includeStdlib: fromSource,
            stdlibLibraryPath: artifactPath
        )
    }
}
