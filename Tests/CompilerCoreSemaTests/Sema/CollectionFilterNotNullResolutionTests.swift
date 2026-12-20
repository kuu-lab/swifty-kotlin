@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFilterNotNullResolutionTests {
    @Test func resolvesNullableReceiverArgumentsFromTheSourceSignatures() throws {
        let ctx = try semaContext(from: """
        fun lists(values: List<List<String?>?>): List<List<String?>> = values.filterNotNull()
        fun iterables(values: Iterable<List<String?>?>): List<List<String?>> = values.filterNotNull()
        fun sequences(values: Sequence<List<String?>?>): Sequence<List<String?>> = values.filterNotNull()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterNotNull"
        }
        #expect(calls.count == 3)
        let files = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.substitutedTypeArguments.count == 1)
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(Set(files) == [
            "__bundled_kotlin/collections/ListFilterHOF.kt",
            "__bundled_kotlin/collections/Iterables.kt",
            "__bundled_kotlin/sequences/SequenceTransformHOF.kt",
        ])
    }

    @Test func keepsLocallyDeclaredOverloadsAvailable() throws {
        _ = try semaContext(from: """
        private fun List<String?>.filterNotNull(): String = "local"
        fun probe(values: List<String?>): String = values.filterNotNull()
        """, includeStdlib: true)
    }
}
