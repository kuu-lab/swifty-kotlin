@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
