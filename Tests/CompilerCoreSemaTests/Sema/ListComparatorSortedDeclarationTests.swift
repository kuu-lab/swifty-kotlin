@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListComparatorSortedDeclarationTests {
    @Test
    func doesNotInventAComparatorSortDeclarationForList() throws {
        _ = try semaContext(from: """
        fun sorted(values: List<Int>): List<Int> =
            values.sortedWith { left: Int, right: Int -> left - right }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func usesTheVisibleNamedOverloadsParameterAndResultTypes() throws {
        let ctx = try semaContext(from: """
        private fun List<Int>.sortedWith(order: String): String = order
        fun sorted(values: List<Int>): String = values.sortedWith(order = "lexical")
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let matches = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "sortedWith"
        }
        #expect(matches.count == 1)
        let binding = try #require(matches.first)
        #expect(binding.parameterMapping == [0: 0])
    }
}
