@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true], [0, 2])
    func testAnonymousObjectOuterRun(useArtifact: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let artifact = useArtifact ? try Self.buildStdlibArtifact() : nil
        let cases = [
            ("anonymous_object_outer_run.kt", "1\n1\n2\n"),
            ("anonymous_object_outer_run_controls.kt", "1\n1\n2\n1\n1\n2\n3\n4\n5\n4\n7\n21\n6\n"),
        ]
        for (file, expected) in cases {
            let source = try diffCaseSource(file, file: #filePath)
            try assertKotlinExecutableOutput(
                source,
                moduleName: "AnonymousObjectOuterRun",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: optLevel,
                stdlibLibraryPath: artifact,
                allowDefaultStdlibLibrary: false,
                timeout: 10
            )
        }
    }
}
