@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct NativeDirectCallSymbolSelectionTests {

    @Test
    func functionValueInvokeExecutesThroughRuntimeTarget() throws {
        let source = """
        fun apply(value: Int, transform: (Int) -> Int): Int = transform(value)

        fun main() {
            val transform: (Int) -> Int = { it + 2 }
            printResult(if (apply(10, transform) == 12) "invoke" else "wrong")
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("direct-call-function-value-\(UUID().uuidString)").path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let sourceManager = SourceManager()
            _ = sourceManager.addFile(path: "__bundled_direct_call_symbol_selection.kt", contents: Data("""
            package kotlin
            @KsSymbolName("__kk_println_raw")
            external fun printResult(value: String)
            """.utf8), origin: .bundledStdlib)
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "NativeDirectCallFunctionValueRuntime",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: .hostDefault(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            ), sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)
            try CodegenPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "invoke\n")
        }
    }
}
