@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct NativeDirectCallSymbolSelectionTests {
    @Test
    func leanBindingMatchesPreviousSelectionForEveryFactCombination() throws {
        for mask in 0 ..< 256 {
            let facts = LeanDirectCallSymbolPlanner.Facts(
                isRuntimeName: mask & (1 << 0) != 0,
                hasValidSymbol: mask & (1 << 1) != 0,
                symbolNameMatchesCallee: mask & (1 << 2) != 0,
                functionLinkNameMatchesCallee: mask & (1 << 3) != 0,
                internalLookupMatchesSymbol: mask & (1 << 4) != 0,
                calleeHasRealTarget: mask & (1 << 5) != 0,
                isFunctionValueInvoke: mask & (1 << 6) != 0,
                isSequenceBuilderRuntimeCall: mask & (1 << 7) != 0
            )
            let decision = try #require(LeanDirectCallSymbolPlanner.select(facts))
            let calleeNamesSymbol: Bool
            if facts.isRuntimeName {
                calleeNamesSymbol = facts.hasValidSymbol
                    && (facts.symbolNameMatchesCallee
                        || facts.functionLinkNameMatchesCallee
                        || facts.internalLookupMatchesSymbol
                        || !facts.calleeHasRealTarget)
            } else {
                calleeNamesSymbol = true
            }
            #expect(decision.calleeNamesSymbol == calleeNamesSymbol)
            #expect(decision.normalizedSymbol == (
                facts.hasValidSymbol
                    && calleeNamesSymbol
                    && !facts.isFunctionValueInvoke
                    && !facts.isSequenceBuilderRuntimeCall
            ))
        }
    }

    @Test
    func sequenceScopeBuilderBridgeUsesRuntimeTargetWithoutStdlibArtifact() throws {
        let source = """
        package kotlin.sequences

        abstract class SequenceScope<T> {
            abstract suspend fun yield(value: T)
        }

        suspend fun emit(scope: SequenceScope<Int>) {
            scope.yield(7)
        }
        """
        try withTemporaryFile(contents: source) { inputPath in
            let irPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("direct-call-sequence-bridge-\(UUID().uuidString).ll").path
            defer { try? FileManager.default.removeItem(atPath: irPath) }
            _ = try runCodegenPipeline(
                inputPath: inputPath,
                moduleName: "NativeDirectCallSequenceBridge",
                emit: .llvmIR,
                outputPath: irPath,
                includeStdlib: false,
                prepareTestStdlibCache: false
            )
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            #expect(ir.contains("@__kk_sequence_builder_yield"))
        }
    }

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
