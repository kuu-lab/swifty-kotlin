@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FlowTransformEmitRegressionTests {
    @Test
    func lexicalEmitTransformDispatch() throws {
        let artifactPath = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/flow_transform_lexical_emit.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FlowTransformLexicalEmit",
            expected: """
            emitter count after transform: 0
            collected: 2
            emitter count: 0
            topLevelHit: false
            emitter count after explicit: 2

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
