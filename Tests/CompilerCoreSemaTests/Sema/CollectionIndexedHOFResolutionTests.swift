@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionIndexedHOFResolutionTests {
    @Test func derivesIndexAndNestedElementTypesFromSourceDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(items: Iterable<List<String?>>, list: List<String?>) {
            val mapped: List<String?> = items.mapIndexed { index, values -> values[index] }
            val mappedNonNull: List<Int> = list.mapIndexedNotNull { index, value -> value?.length?.plus(index) }
            val filtered: List<List<String?>> = items.filterIndexed { index, values -> values.size > index }
            items.forEachIndexed { index, values -> println(values[index]) }
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = ["mapIndexed", "mapIndexedNotNull", "filterIndexed", "forEachIndexed"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return names.contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == names.count)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test func rejectsIndexedPredicateReturningInt() throws {
        _ = try semaContext(from: """
        fun probe(items: List<Int>) = items.filterIndexed { index, value -> index + value }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
