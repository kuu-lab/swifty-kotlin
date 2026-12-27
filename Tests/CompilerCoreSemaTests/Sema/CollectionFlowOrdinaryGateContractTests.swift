@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFlowOrdinaryGateContractTests {
    @Test
    func unannotatedReductionLambdaKeepsLexicalExtension() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.reduce(operation: (Int, Int) -> Int): String = "selected"
        fun unnamed(xs: List<Int>): String = xs.reduce { a, b -> a + b }
        fun named(xs: List<Int>): String = xs.reduce(operation = { a, b -> a + b })
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expected = try #require(ctx.symbol("probe.reduce"))
        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, args, _) = expr,
                  name == ctx.interner.intern("reduce")
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(binding.chosenCallee == expected)
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            let lambda = try #require(args.first?.expr)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(lambda))
            count += 1
        }
        #expect(count == 2)
    }
}
