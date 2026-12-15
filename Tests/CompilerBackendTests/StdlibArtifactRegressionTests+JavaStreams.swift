@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test(arguments: [false, true])
    func testGenericJavaStreamSingleUseAcrossSourceAndFreshArtifact(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/java_util_stream_single_use.kt"
        ), encoding: .utf8)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "JavaStreamSingleUse",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0, "stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
            boxed=1
            boxed-again=used
            mapToObj=[value1!]
            mapToObj-source-again=used
            mapToObj-result-again=used
            intermediate-source-again=used
            pipeline=[30]
            pipeline-again=used

            """)
    }
}
