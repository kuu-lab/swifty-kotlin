#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendArrayConversionTests {
    private static let legacyArrayConversionIRCallees = [
        "@kk_array_toMutableList(", "@__kk_array_copyOf(", "@__kk_array_toList(",
    ]

    /// Codegen declares the full runtime ABI surface up front regardless of
    /// use (unlike the fully-deleted `kk_map_*` symbols `CodegenBackendMapHOFTests`
    /// checks for), so a still-live bridge always appears as a bare `declare`
    /// — only a `call ... @name(` site would mean a redirect fired.
    private func expectNoLegacyArrayConversionIR(_ ir: String) {
        for legacy in Self.legacyArrayConversionIRCallees {
            #expect(!ir.contains("call i64 \(legacy)"), "the legacy rewrite \(legacy) must not be called from codegen")
        }
    }

    @Test
    func arrayConversionsKeepSourceCalleesThroughStdlibArtifact() throws {
        let source = """
        fun main() {
            val ints = intArrayOf(1, 2, 3)
            val longs = longArrayOf(1L, 2L, 3L)
            val generic = arrayOf(1, 2, 3)
            println(ints.toList())
            println(ints.toMutableList())
            println(longs.toMutableList())
            println(generic.toList())
            println(generic.toMutableList())
            println(ints.sliceArray(0..1).toList())
            println(ints.reversedArray().toList())
            println(ints.asList())
            println(ints.copyOf().toList())
        }
        """
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "ArrayConversionArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let llvmPath = try #require(ctx.generatedLLVMIRPath)
            expectNoLegacyArrayConversionIR(try String(contentsOfFile: llvmPath, encoding: .utf8))
        }
    }
}
#endif
