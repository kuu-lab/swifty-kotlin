@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true], [0, 2])
    func testAnonymousObjectOuterRun(useArtifact: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let cases = [
            ("anonymous_object_outer_run.kt", "1\n1\n2\n"),
            ("anonymous_object_outer_run_controls.kt", "1\n1\n2\n1\n1\n2\n3\n4\n5\n4\n7\n21\n6\n"),
        ]
        for (file, expected) in cases {
            let source = try diffCaseSource(file, file: #filePath)
            let result = try runStdlibArtifact(
                source: source,
                moduleName: "AnonymousObjectOuterRun",
                useArtifact: useArtifact,
                optLevel: optLevel,
                timeout: 10
            )
            #expect(result.exitCode == 0)
            #expect(result.stdout == expected, "\(file), artifact: \(useArtifact), optimization: \(optimization)")
            #expect(result.stderr.isEmpty)
        }
    }
}
