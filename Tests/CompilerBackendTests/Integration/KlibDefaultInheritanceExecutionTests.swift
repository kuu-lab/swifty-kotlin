import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibDefaultInheritanceExecutionTests {
    @Test(arguments: [0, 2])
    func callsDiamondOverrideFromSeparateKlib(optimization: Int) throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/OverrideDiamond")
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let output = directory.appendingPathComponent("main").path
        let options = CompilerOptions(
            moduleName: "KlibDiamondConsumer",
            inputs: [fixture.appendingPathComponent("Consumer.kt").path],
            outputPath: output, emit: .executable,
            searchPaths: [fixture.appendingPathComponent("diamond.klib").path],
            target: .hostDefault(), optLevel: optimization == 0 ? .O0 : .O2,
            includeStdlib: false
        )
        let sources = SourceManager()
        _ = sources.addFile(path: "__bundled_kotlin/internal/KsSymbolName.kt", contents: Data("""
        package kotlin.internal
        internal annotation class KsSymbolName(val name: String)
        """.utf8), origin: .bundledStdlib)
        _ = sources.addFile(path: "__bundled_kotlin/io/Console.kt", contents: Data("""
        package kotlin.io
        import kotlin.internal.KsSymbolName

        @KsSymbolName("__kk_println_raw")
        private external fun printLine(message: String)

        fun println(message: Int) = printLine(message.toString())
        """.utf8), origin: .bundledStdlib)
        let ctx = CompilationContext(
            options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        for phase in makeBackendPhases() {
            try phase.run(ctx)
        }

        let run = try CommandRunner.run(executable: output, arguments: [])
        #expect(run.exitCode == 0, "\(run.stderr)")
        #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "73\n75\n23\n46\n")
    }
}
