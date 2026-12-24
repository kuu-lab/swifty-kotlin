@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListBinarySearchScopeResolutionTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int>.binarySearch(label: String): String = label
            """,
            """
            package witness
            import alternate.binarySearch
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.binarySearch(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("binarySearch")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "binarySearch"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}
