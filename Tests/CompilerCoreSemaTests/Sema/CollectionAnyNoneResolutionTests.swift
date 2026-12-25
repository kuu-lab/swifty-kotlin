@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionAnyNoneResolutionTests {
    @Test func resolvesZeroArgumentAndPredicateFormsFromDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(list: List<String?>, nested: Iterable<List<String?>>,
                  map: Map<String, Int>, stream: Sequence<String?>): Boolean =
            list.any() && list.none { it?.length == 1 } &&
            nested.none() && nested.any { it[0] != null } &&
            map.any() && map.none { it.key.length == it.value } &&
            stream.none() && stream.any { it?.length == 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ["any", "none"].contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 8)
        var declarations = [String: Int]()
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            declarations[ctx.sourceManager.path(of: file), default: 0] += 1
        }
        #expect(declarations == [
            "__bundled_kotlin/collections/ListSearchHOF.kt": 2,
            "__bundled_kotlin/collections/Iterables.kt": 2,
            "__bundled_kotlin/collections/MapHOF.kt": 2,
            "__bundled_kotlin/sequences/SequenceAggregateHOF.kt": 2,
        ])
    }

    @Test func sequenceAndIterableAnyPredicatesRequireDeclarationsWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun sequence(values: Sequence<Int>, predicate: (Int) -> Boolean) = values.any(predicate)
        fun <S : Sequence<Int>> bounded(values: S, predicate: (Int) -> Boolean) = values.any(predicate)
        fun iterable(values: Iterable<Int>, predicate: (Int) -> Boolean) = values.any(predicate)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)], includeStdlib: false)
    }

    @Test func userSequenceAnyPredicateBindsWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        package witness
        fun Sequence<Int>.any(predicate: (String) -> Boolean): String =
            if (predicate("user")) "user extension" else "unexpected"
        fun <S : Sequence<Int>> use(values: S): String = values.any(predicate = { it.length > 0 })
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ["witness", "any"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }

    @Test func keepsLexicalOverloadsForBothNames() throws {
        _ = try semaContext(from: """
        private fun List<Int>.any(predicate: (String) -> Boolean): String =
            if (predicate("new")) "local" else "wrong"
        private fun List<Int>.none(): String = "local"
        fun lexical(items: List<Int>): String = items.any { it.length > 0 } + items.none()
        """, includeStdlib: true)
    }
}
