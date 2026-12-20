@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFilterResolutionTests {
    @Test func usesTheDeclaredPredicateAndResultTypes() throws {
        let ctx = try semaContext(from: """
        fun lists(values: List<List<String?>>): List<List<String?>> =
            values.filter { it[0]?.length == 2 }
        fun iterables(values: Iterable<String?>): List<String?> =
            values.filter { it?.length == 2 }
        fun map(values: Map<String, String?>): Map<String, String?> =
            values.filter { it.key.length == 2 && it.value != null }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filter"
        }
        #expect(calls.count == 3)
        let files = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            let source = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: source)
        }
        #expect(Set(files) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/collections/MapHOF.kt",
        ])
    }

    @Test func honorsALexicallyScopedOverloadWithADifferentCallbackType() throws {
        _ = try semaContext(from: """
        private fun List<Int>.filter(predicate: (String) -> Boolean): String =
            if (predicate("match")) "selected" else "not selected"
        fun probe(values: List<Int>): String = values.filter { it.length > 0 }
        """, includeStdlib: true)
    }
}
