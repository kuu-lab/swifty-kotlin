@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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

@Suite
struct WithIndexDeclarationResolutionTests {
    @Test
    func declarationsPreserveIndexedElementAndResultTypes() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): Iterable<IndexedValue<Int>> = value.withIndex()
        fun iterable(value: Iterable<String>): Iterable<IndexedValue<String>> = value.withIndex()
        fun sequence(value: Sequence<Int>?): Sequence<IndexedValue<Int>>? = value?.withIndex()
        fun array(value: Array<out String>): Iterable<IndexedValue<String>> = value.withIndex()
        fun primitive(value: IntArray): Iterable<IndexedValue<Int>> = value.withIndex()
        fun iterator(value: Iterator<String>): Iterator<IndexedValue<String>> = value.withIndex()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("withIndex")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func missingAndInvalidWithIndexDeclarationsAreNotFabricated() throws {
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.withIndex()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "withIndex")])
        _ = try semaContext(from: """
        fun wrong(value: List<Int>) = value.withIndex(42)
        fun map(value: Map<Int, Int>) = value.withIndex()
        """, expecting: [.error(count: 2)], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
