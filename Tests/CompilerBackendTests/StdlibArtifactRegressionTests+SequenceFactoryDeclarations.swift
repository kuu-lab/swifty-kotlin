@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func sequenceFactoriesExposeOneDeclarationPerRuntimeEntry(imported: Bool) throws {
        let artifact: String?
        if imported {
            artifact = try ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
                ?? Self.buildStdlibArtifact()
        } else {
            artifact = nil
        }
        let source = """
        fun userOverload(): Int {
            fun sequence(value: Int): Int = value + 1
            fun iterator(value: Int): Int = value + 2
            return sequence(8) + iterator(8)
        }

        fun main() {
            val values = sequence { yield(1); yieldAll(listOf(2, 3)) }
            val cursor = iterator { yieldAll(listOf(4, 5, 6)) }
            val emptySequence = sequence<Int> {}
            val emptyIterator = iterator<Int> {}
            userOverload()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: !imported,
                stdlibLibraryPath: artifact,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            try assertNoDiagnosticErrors(ctx)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let userCalls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
                if case .call = expr { return true }
                return false
            }.compactMap { sema.bindings.callBinding(for: $0) }
            for (name, link) in [
                ("sequence", "__kk_sequence_builder_build"),
                ("iterator", "__kk_iterator_builder_build"),
            ] {
                let path = ["kotlin", "sequences", name].map(ctx.interner.intern)
                let candidates = sema.symbols.lookupAll(fqName: path).filter {
                    sema.symbols.symbol($0)?.kind == .function
                }
                #expect(candidates.count == 1, "Duplicate kotlin.sequences.\(name)")
                let builder = try #require(candidates.first)
                #expect(sema.symbols.externalLinkName(for: builder) == link)
                #expect(sema.symbols.isSourceBackedSymbol(builder))
                let calls = userCalls.filter { $0.chosenCallee == builder }
                #expect(calls.count == 2)
            }
        }
    }
}
