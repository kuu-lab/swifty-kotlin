@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension KlibBodyExecutionTests {
    @Test
    func initializesImportedKlibDependenciesOnceBeforeDependents() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/DependencyOrder")

        try withTemporaryFile(contents: """
        import kliborder.top.topValue
        fun main() {
            println(if (topValue == 81) "81" else "unexpected value")
        }
        """) { source in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let sources = SourceManager()
            _ = sources.addFile(path: "__bundled_klib_dependency_console.kt", contents: Data("""
            package kotlin.io
            @KsSymbolName("__kk_println_raw")
            external fun println(message: String)
            """.utf8), origin: .bundledStdlib)
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "KlibDependencyOrder",
                    inputs: [source],
                    outputPath: output,
                    emit: .executable,
                    searchPaths: ["top", "base", "middle"].map { fixture.appendingPathComponent("\($0).klib").path },
                    target: .hostDefault(),
                    optLevel: optimization == 0 ? .O0 : .O2,
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
            )

            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)

            let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "base\nmiddle\ntop\n81\n")
        }
    }
}
