@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testGCObjectPropertyAccessorsThroughArtifactAndSource(useArtifact: Bool) throws {
        let source = try diffCaseSource(
            "stdlib_kotlin_native_runtime_GC_GC_n.kt", file: #filePath
        )
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let expected = try String(
            contentsOf: repoRoot.appendingPathComponent(
                "Scripts/diff_cases/stdlib_kotlin_native_runtime_GC_GC_n.expected"
            ),
            encoding: .utf8
        )

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "KUU2683GCObjectPropertyAccessors",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(
            result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected,
            "GC object property output diverged (useArtifact=\(useArtifact))"
        )
    }
}
