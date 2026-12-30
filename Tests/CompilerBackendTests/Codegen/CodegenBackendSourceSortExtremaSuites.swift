#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendIterableSortedTests {

    @Test
    func testCodegenIterableSortedFamilyUsesSourceBackedDeclarations() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let cases: [(name: String, output: String)] = [
            (
                "stdlib_kotlin_collections_Iterable_sorted",
                """
                [1, 1, 2, 3]
                1
                [3, 2, 1, 1]
                1
                [a1, a2, b2, b1]
                1
                []
                [7]
                selector failed
                1
                """ + "\n"
            ),
            (
                "stdlib_kotlin_collections_Iterable_sortedByDescending",
                """
                [b2, b1, a1, a2]
                1
                """ + "\n"
            ),
            (
                "stdlib_kotlin_collections_Iterable_sortedWith",
                """
                [null, a, bb1, bb2]
                1
                comparator failed
                1
                """ + "\n"
            ),
        ]

        for (index, testCase) in cases.enumerated() {
            let sourceURL = root.appendingPathComponent(
                "Tests/SharedFixtures/Kotlin/\(testCase.name).kt",
                isDirectory: false
            )
            let source = try String(contentsOf: sourceURL, encoding: .utf8)
            try withTemporaryFile(contents: source) { path in
                let outputBase = FileManager.default.temporaryDirectory
                    .appendingPathComponent("iterable-sorted-\(index)-\(UUID().uuidString)")
                    .path
                defer { removeTestExecutable(atPath: outputBase) }
                let ctx = try runCodegenPipeline(
                    inputPath: path,
                    moduleName: "IterableSorted\(index)",
                    outputPath: outputBase
                )
                try LinkPhase().run(ctx)
                let result = try CommandRunner.run(executable: outputBase, arguments: [])
                let stdout = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
                #expect(stdout == testCase.output, "Unexpected output for \(testCase.name)")
            }
        }
    }
}

@Suite
struct CodegenBackendListSortExtremaTests {
    /// The legacy `kk_list_*` sorting/extrema ABI surface, in LLVM IR call /
    /// declaration form.  The trailing `(` keeps `@kk_list_sorted` from
    /// matching `@kk_list_sortedWith`.
    private static let legacyListSortExtremaIRCallees = [
        "@kk_list_sorted(", "@kk_list_sorted_primitive(",
        "@kk_list_sortedBy(", "@kk_list_sortedBy_primitive(",
        "@kk_list_sortedDescending(", "@kk_list_sortedDescending_primitive(",
        "@kk_list_sortedByDescending(", "@kk_list_sortedByDescending_primitive(",
        "@kk_list_sortedWith(",
        "@kk_list_max(", "@kk_list_maxOrNull(", "@kk_list_maxBy(",
        "@kk_list_maxByOrNull(", "@kk_list_maxOfOrNull(",
        "@kk_list_min(", "@kk_list_minOrNull(", "@kk_list_minBy(",
        "@kk_list_minByOrNull(", "@kk_list_minOfOrNull(",
        "@kk_list_shuffled(", "@kk_list_shuffled_random(",
    ]

    private func expectNoLegacySortExtremaIR(_ ir: String) {
        for legacy in Self.legacyListSortExtremaIRCallees {
            #expect(!ir.contains(legacy), "the legacy rewrite \(legacy) must not reach codegen")
        }
    }

    private func readGeneratedIR(_ ctx: CompilationContext) throws -> String {
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let llvmPath = try #require(ctx.generatedLLVMIRPath)
        return try String(contentsOfFile: llvmPath, encoding: .utf8)
    }

    @Test
    func listSortExtremaKeepSourceCalleesThroughStdlibArtifact() throws {
        try withTemporaryFile(contents: KotlinSourceFixtures.listSortExtremaCoverage) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "ListSortExtremaArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            expectNoLegacySortExtremaIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func listSortExtremaKeepSourceCalleesWithStdlibFromSource() throws {
        try withTemporaryFile(contents: KotlinSourceFixtures.listSortExtremaCoverage) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "ListSortExtremaSourceIR",
                emit: .llvmIR,
                outputPath: outputBase,
                allowDefaultStdlibLibrary: false
            )

            expectNoLegacySortExtremaIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func floatingPointListMinUsesIterableSpecializationsWithStdlibFromSource() throws {
        let source = """
        fun main() {
            println(listOf(3.0, 1.0).min())
            println(listOf(3.0f, 1.0f).min())
            println(listOf(3.0, 1.0).minOrNull())
            println(listOf(3.0f, 1.0f).minOrNull())
            println(listOf(Double.NaN, 1.0).min().isNaN())
            println(1.0 / listOf(0.0, -0.0).min())
            println(listOf(Float.NaN, 1.0f).min().isNaN())
            println(1.0f / listOf(0.0f, -0.0f).min())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "FloatingPointListMinSourceRuntime",
            expected: "1.0\n1.0\n1.0\n1.0\ntrue\n-Infinity\ntrue\n-Infinity\n",
            allowDefaultStdlibLibrary: false
        )
    }

}
#endif
