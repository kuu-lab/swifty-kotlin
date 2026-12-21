#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMapHOFTests {
    /// The legacy `kk_map_*` HOF ABI surface, in LLVM IR call / declaration
    /// form. The trailing `(` keeps `@kk_map_map` from matching a longer name
    /// with the same prefix.
    private static let legacyMapHOFIRCallees = [
        "@kk_map_map(", "@kk_map_filter(", "@kk_map_forEach(",
        "@kk_map_mapValues(", "@kk_map_mapKeys(",
        "@kk_map_filterKeys(", "@kk_map_filterValues(",
        "@kk_map_flatMap(", "@kk_map_any(", "@kk_map_all(", "@kk_map_none(",
        "@kk_map_maxByOrNull(", "@kk_map_minByOrNull(",
    ]

    private static let allFamiliesSource = """
    fun main() {
        val m: Map<String, Int> = mapOf("a" to 1, "b" to 2, "c" to 3)
        println(m.map { it.value })
        println(m.filter { it.value > 1 })
        println(m.filterNot { it.value > 1 })
        println(m.mapNotNull { if (it.value > 1) it.value else null })
        m.forEach { println(it.key) }
        println(m.mapValues { it.value * 2 })
        println(m.mapKeys { it.key + "!" })
        println(m.filterKeys { it != "a" })
        println(m.filterValues { it != 1 })
        println(m.flatMap { listOf(it.value, it.value) })
        println(m.any { it.value > 2 })
        println(m.all { it.value > 0 })
        println(m.none { it.value < 0 })
        println(m.maxByOrNull { it.value })
        println(m.minByOrNull { it.value })
    }
    """

    private func expectNoLegacyMapHOFIR(_ ir: String) {
        for legacy in Self.legacyMapHOFIRCallees {
            #expect(!ir.contains(legacy), "the legacy rewrite \(legacy) must not reach codegen")
        }
    }

    private func readGeneratedIR(_ ctx: CompilationContext) throws -> String {
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let llvmPath = try #require(ctx.generatedLLVMIRPath)
        return try String(contentsOfFile: llvmPath, encoding: .utf8)
    }

    @Test
    func mapHOFKeepSourceCalleesThroughStdlibArtifact() throws {
        try withTemporaryFile(contents: Self.allFamiliesSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MapHOFArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            expectNoLegacyMapHOFIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func mapHOFKeepSourceCalleesWithStdlibFromSource() throws {
        try withTemporaryFile(contents: Self.allFamiliesSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "MapHOFSourceIR",
                emit: .llvmIR,
                outputPath: outputBase,
                allowDefaultStdlibLibrary: false
            )

            expectNoLegacyMapHOFIR(try readGeneratedIR(ctx))
        }
    }

}
#endif
