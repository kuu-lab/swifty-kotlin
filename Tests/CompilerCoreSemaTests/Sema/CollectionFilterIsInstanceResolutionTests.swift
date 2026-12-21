@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFilterIsInstanceResolutionTests {
    @Test func resolvesReifiedArgumentsFromSourceSignatures() throws {
        let ctx = try semaContext(from: """
        fun fromList(items: List<Any?>): List<String> = items.filterIsInstance<String>()
        fun fromIterable(items: Iterable<Any?>): List<String?> = items.filterIsInstance<String?>()
        fun fromSequence(items: Sequence<Any?>): Sequence<Int> = items.filterIsInstance<Int>()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return ctx.interner.resolve(callee) == "filterIsInstance"
        }
        #expect(calls.count == 3)
        let bindings = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call))
        }
        for binding in bindings {
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == 1)
        }
        #expect(bindings.map(\.substitutedTypeArguments) == [
            [sema.types.stringType],
            [sema.types.makeNullable(sema.types.stringType)],
            [sema.types.intType],
        ])
    }

    @Test func rejectsMissingUnconstrainedReifiedParameter() throws {
        _ = try semaContext(from: """
        fun probe(items: List<Any>) {
            items.filterIsInstance()
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
