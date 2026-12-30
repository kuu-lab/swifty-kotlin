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


@Suite
struct CanonicalMapEntryFallbackOwnershipTests {
    @Test(arguments: ["factorySource", "factoryArtifact", "canonicalSource", "canonicalArtifact",
                      "foreignSource", "foreignArtifact"])
    func fallbackElementOwnersMustBeActualCanonicalEntryInterfaces(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let factory = mode.hasPrefix("factory")
        let canonical = mode.hasPrefix("canonical")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MapEntryOwners.kklib")
        let provider: [(String, String)]
        if factory {
            provider = [("/virtual/map-owner.kt", """
                package kotlin.collections
                interface Map<K,V> { fun Entry(): String }
                """)]
        } else if canonical {
            provider = [("/virtual/map-owner.kt", """
                package kotlin.collections
                interface Map<K,V> {
                    fun Entry(): String
                    interface Entry<K,V> { val key: K; val value: V }
                }
                """)]
        } else {
            provider = [("/virtual/map-owner.kt", "package kotlin.collections; interface Map<K,V>"),
                        ("/virtual/foreign-entry.kt", "package foreign; interface Entry<K,V>")]
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: provider.map(\.0),
                moduleName: "MapEntryOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, source) in provider {
                _ = producer.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        func context(_ source: String) -> CompilationContext {
            let path = "/virtual/map-consumer.kt"
            let all = imported ? [(path, source)] : provider + [(path, source)]
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: all.map(\.0),
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, contents) in all {
                _ = ctx.sourceManager.addFile(path: path, contents: Data(contents.utf8))
            }
            return ctx
        }
        let source = """
            package client
            fun witness(m: Map<Int,String>): Map<Int,String> = m
            """ + ((factory || canonical) ? "\nfun own(m: Map<Int,String>): String = m.Entry()" : "")
            + (canonical ? "\nfun real(e: Map.Entry<Int,String>): Int = e.key" : "")
        let ctx = context(source)
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let names = KnownCompilerNames(interner: interner)
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        let receivers = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .nameRef(name, _) = expression, name == interner.intern("m") else { return nil }
            let id = ExprID(rawValue: Int32(index))
            guard let type = sema.bindings.exprType(for: id),
                  case let .classType(nominal) = sema.types.kind(of: type),
                  sema.symbols.symbol(nominal.classSymbol)?.fqName == names.kotlinCollectionsMapFQName
            else { return nil }
            return id
        }
        let receiver = try #require(receivers.first)
        let receiverType = try #require(sema.bindings.exprType(for: receiver))
        let direct = driver.callChecker.getCollectionElementType(receiverType, sema: sema, interner: interner)
        let fallback = driver.callChecker.collectionFallbackElementType(receiverID: receiver, sema: sema, interner: interner)
        let entryCandidates = sema.symbols.lookupAll(fqName: names.kotlinCollectionsMapEntryFQName)
        let interface = entryCandidates.first { sema.symbols.symbol($0)?.kind == .interface }
        if factory {
            #expect(interface == nil)
            let callable = try #require(entryCandidates.first { sema.symbols.symbol($0)?.kind == .function })
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == callable }.count == 1)
        }
        if canonical || (imported && !factory) {
            // The imported bare compatibility shell is also an actual
            // interface when no authored nested Entry exists.
            let owner = try #require(interface)
            let expected = sema.types.make(.classType(ClassType(classSymbol: owner,
                args: [.out(sema.types.intType), .out(sema.types.stringType)], nullability: .nonNull)))
            #expect(direct == expected)
            #expect(fallback == expected)
        } else {
            #expect(interface == nil)
            let pair = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Pair"].map(interner.intern)))
            #expect(sema.symbols.symbol(pair)?.kind == .class)
            let expected = sema.types.make(.classType(ClassType(classSymbol: pair,
                args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)], nullability: .nonNull)))
            // Preserve the separate existing absence paths, not the fabrications.
            #expect(direct == expected)
            #expect(fallback == sema.types.anyType)
        }
        if !canonical {
            let invalid = context("""
                package client
                fun missing(m: Map<Int,String>) = m.map { it.key }
                fun missingEntries(m: Map<Int,String>) = m.entries
                """)
            try CompilerTestSupport.runSema(invalid)
            // Imported compatibility shells can supply entries, but neither
            // test-only Map declaration supplies an actual map transform.
            #expect(invalid.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("map")
            })
        }
    }
}
#endif
