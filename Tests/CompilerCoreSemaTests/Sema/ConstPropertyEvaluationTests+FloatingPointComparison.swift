@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstPropertyEvaluationTests {
    @Test
    func floatingPointConstantsAndAnnotationArgumentsUseTotalOrder() throws {
        let ctx = try semaContext(from: """
        package floatingcomparison

        const val zeroEquality = -0.0f == 0.0f
        const val nanOrder = (0.0 / 0.0) > (1.0 / 0.0)

        annotation class FloatingComparison(val zero: Boolean, val nan: Boolean)
        @FloatingComparison(0.0f > -0.0f, (0.0 / 0.0) == (0.0 / 0.0))
        class Tagged {}
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let packageName = ctx.interner.intern("floatingcomparison")
        for (name, expected) in [
            ("zeroEquality", KIRExprKind.boolLiteral(false)),
            ("nanOrder", .boolLiteral(true)),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern(name)]))
            #expect(sema.symbols.constValueExprKind(for: symbol) == expected, "Incorrect constant for \(name)")
        }

        let tagged = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern("Tagged")]))
        let annotation = try #require(sema.symbols.annotations(for: tagged).first { $0.annotationFQName == "floatingcomparison.FloatingComparison" })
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
