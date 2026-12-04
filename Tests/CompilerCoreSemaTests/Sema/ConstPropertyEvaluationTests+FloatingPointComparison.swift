@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstPropertyEvaluationTests {
    @Test
    func floatingPointAnnotationArgumentsUseConstantOrdering() throws {
        let ctx = try semaContext(from: """
        annotation class Comparison(val zero: Boolean, val nan: Boolean)
        @Comparison(-0.0f < 0.0f, (0.0 / 0.0) == (0.0 / 0.0)) class Tagged
        """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tagged = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Tagged")]))
        let annotation = try #require(sema.symbols.annotations(for: tagged).first { $0.annotationFQName == "Comparison" })
        let factory = try #require(annotation.factorySymbol)
        let construction = try #require(sema.bindings.annotationFactoryExpressions[factory])
        guard case let .call(_, _, arguments, _) = ast.arena.expr(construction) else {
            Issue.record("Expected an annotation constructor call")
            return
        }

        let evaluator = ConstPropertyEvaluator(ast: ast, sema: sema, interner: ctx.interner)
        #expect(arguments.map { evaluator.constantExpression($0.expr) } == [.boolLiteral(true), .boolLiteral(true)])
    }
}
