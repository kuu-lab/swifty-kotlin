@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionEndpointResolutionTests {
    @Test func bindsFirstLastAndSingleToDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
        private fun List<Int>.first(): String = "local"
        private fun Iterable<List<Int>>.single(fallback: String): String = fallback
        fun lexical(values: List<Int>): String = values.first()
        fun probe(items: Iterable<List<Int>>, list: List<String?>) {
            val first: List<Int> = items.first()
            val last: List<Int> = items.last()
            val single: List<Int> = items.single()
            val matching: String? = list.single { it?.length == 1 }
            val firstMatching: String? = list.first { it?.length == 1 }
            val lastMatching: String? = list.last { it?.length == 1 }
            val singleMatching: String? = list.singleOrNull { it?.length == 1 }
            val optional: List<Int>? = items.singleOrNull()
            val fromUser: String = items.single("fallback")
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = ["first", "last", "single", "singleOrNull"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return names.contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 10)
        var declarations = [String: Int]()
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            let path = ctx.sourceManager.path(of: file)
            declarations[path.hasPrefix("__bundled_kotlin/") ? path : "user", default: 0] += 1
        }
        #expect(declarations["__bundled_kotlin/collections/Iterables.kt"] == 4)
        #expect(declarations["__bundled_kotlin/collections/ListSearchHOF.kt"] == 4)
        #expect(declarations["user"] == 2)
    }
}
