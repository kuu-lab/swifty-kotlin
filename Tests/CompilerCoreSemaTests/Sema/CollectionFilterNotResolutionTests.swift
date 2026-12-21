@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFilterNotResolutionTests {
    @Test func resolvesPredicatesFromDeclaredReceiverElementTypes() throws {
        let ctx = try semaContext(from: """
        fun list(xs: List<String?>): List<String?> = xs.filterNot { it == null }
        fun iterable(xs: Iterable<List<String?>>): List<List<String?>> =
            xs.filterNot { it[0] == null }
        fun map(xs: Map<String, Int>): Map<String, Int> =
            xs.filterNot { it.key.length == it.value }
        fun sequence(xs: Sequence<String?>): Sequence<String?> =
            xs.filterNot { it?.length == 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterNot"
        }
        #expect(calls.count == 4)
        let paths = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(Set(paths) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/collections/MapHOF.kt",
            "__bundled_kotlin/sequences/SequenceTransformHOF.kt",
        ])
    }

    @Test func resolvesLexicallyDeclaredFilterNotBeforeDefaultImport() throws {
        _ = try semaContext(from: """
        private fun List<Int>.filterNot(predicate: (String) -> Boolean): String =
            if (predicate("xy")) "local" else "wrong"
        fun local(xs: List<Int>): String = xs.filterNot { it.length == 2 }
        """, includeStdlib: true)
    }
}
