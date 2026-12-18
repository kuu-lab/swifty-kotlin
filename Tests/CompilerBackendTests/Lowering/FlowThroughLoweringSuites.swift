#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FlowCollectEmitRegressionTests {
    @Test(arguments: [false, true])
    func lexicalEmitAndNestedForwarding(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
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
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

@Suite
struct FlowTransformEmitRegressionTests {
    @Test(arguments: [false, true])
    func lexicalEmitTransformDispatch(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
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
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

@Suite
struct LoweringCodegenRegressionTests {
    @Test
    func testKxMiniRunBlockingDelayExecutableProducesSuspendResult() throws {
        let source = """
        import kotlinx.coroutines.delay
        import kotlinx.coroutines.runBlocking

        suspend fun delayedValue(): Int {
            delay(1)
            return 42
        }
        fun main() {
            println(runBlocking { delayedValue() })
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "KxMiniExecutable",
                emit: .executable,
                outputPath: outputPath
            )
            try runToLowering(ctx)
            do {
                try CodegenPhase().run(ctx)
                try LinkPhase().run(ctx)
            } catch {
                Issue.record("Compilation failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)")
                return
            }

            #expect(FileManager.default.fileExists(atPath: outputPath))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.stdout.trimmingCharacters(in: .newlines) == "42")
        }
    }
}
#endif
