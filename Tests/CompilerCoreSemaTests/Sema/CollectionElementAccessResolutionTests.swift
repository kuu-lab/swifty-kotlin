@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionElementAccessResolutionTests {
    @Test func selectsSourceOverloadsAndPreservesNestedNullableElementTypes() throws {
        let ctx = try semaContext(from: """
        private fun Iterable<List<String?>>.elementAt(index: String): String = index
        private fun Iterable<List<String?>>.elementAtOrNull(index: String): String = index

        fun probe(xs: Iterable<List<String?>>, list: List<String?>) {
            val nested: List<String?> = xs.elementAt(0)
            val nestedNullable: List<String?>? = xs.elementAtOrNull(-1)
            val fromList: String? = list.elementAt(0)
            val fromListNullable: String? = list.elementAtOrNull(-1)
            val customAt: String = xs.elementAt("first")
            val customAtOrNull: String = xs.elementAtOrNull("first")
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var paths: [String: Int] = [:]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ["elementAt", "elementAtOrNull"].contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == 6)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            let path = ctx.sourceManager.path(of: file)
            paths[path.hasPrefix("__bundled_kotlin/") ? path : "user", default: 0] += 1
        }
        #expect(paths["__bundled_kotlin/collections/Iterables.kt"] == 2)
        #expect(paths["__bundled_kotlin/collections/ListAccessHOF.kt"] == 2)
        #expect(paths["user"] == 2)
    }

    @Test(arguments: ["elementAt", "elementAtOrNull"])
    func rejectsNonexistentOverload(_ name: String) throws {
        _ = try semaContext(from: """
        fun probe(values: List<Int>) = values.\(name)("not an index")
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
