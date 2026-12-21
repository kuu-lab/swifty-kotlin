#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionBuilderDSLTests {
    /// Legacy runtime entry points the `CollectionLiteralLoweringPass` rewrite
    /// substitutes.  The trailing `(` keeps `__kk_build_list` from matching
    /// `__kk_build_list_with_capacity`, and none of them match the source-backed
    /// `__kk_builder_*` helpers.  The `set` pair is kept after
    /// RF-LOWER-CALL-005 deleted that rewrite, as a guard against its return.
    private static let legacyBuilderIRCallees = [
        "@__kk_build_list(", "@__kk_build_list_with_capacity(",
        "@__kk_build_set(", "@__kk_build_set_with_capacity(",
        "@__kk_build_map(", "@__kk_build_map_with_capacity(",
    ]

    private static let allOverloadsSource = """
    fun main() {
        val listNoCapacity = buildList { add(1) }
        val listWithCapacity = buildList(4) { add(2) }
        val setNoCapacity = buildSet { add("x") }
        val setWithCapacity = buildSet(4) { add("y") }
        val mapNoCapacity = buildMap { put("k", 1) }
        val mapWithCapacity = buildMap(4) { put("k", 2) }
        println(listNoCapacity.size + listWithCapacity.size)
        println(setNoCapacity.size + setWithCapacity.size)
        println(mapNoCapacity.size + mapWithCapacity.size)
    }
    """

    private func expectNoLegacyBuilderIR(_ ir: String) {
        for legacy in Self.legacyBuilderIRCallees {
            #expect(!ir.contains(legacy), "the legacy rewrite \(legacy) must not reach codegen")
        }
    }

    private func readGeneratedIR(_ ctx: CompilationContext) throws -> String {
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let llvmPath = try #require(ctx.generatedLLVMIRPath)
        return try String(contentsOfFile: llvmPath, encoding: .utf8)
    }

    @Test
    func builderDSLAvoidsLegacyBuilderHelpersThroughStdlibArtifact() throws {
        try withTemporaryFile(contents: Self.allOverloadsSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "BuilderDSLArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            expectNoLegacyBuilderIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func builderDSLAvoidsLegacyBuilderHelpersWithStdlibFromSource() throws {
        try withTemporaryFile(contents: Self.allOverloadsSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "BuilderDSLSourceIR",
                emit: .llvmIR,
                outputPath: outputBase,
                allowDefaultStdlibLibrary: false
            )

            expectNoLegacyBuilderIR(try readGeneratedIR(ctx))
        }
    }
}
#endif
