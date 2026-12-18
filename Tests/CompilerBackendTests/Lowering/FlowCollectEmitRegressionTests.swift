@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FlowCollectEmitRegressionTests {
    @Test
    func lexicalEmitAndNestedForwarding() throws {
        let artifactPath = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/flow_collect_lexical_emit.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowCollectLexicalEmit",
            expected: """
            [1, 2]
            [1, 2, 3, 4]
            [1, 2, 3, 4, 5, 6]
            [7, 8]
            [7, 8]

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
