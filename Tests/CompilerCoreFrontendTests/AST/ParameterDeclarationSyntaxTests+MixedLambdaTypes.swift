#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension LambdaDestructuringTypedEntriesTests {
    @Test(arguments: [
        "(f: () -> Int, `a b`: Pair<Int, Int>): Pair<() -> Int, Pair<Int, Int>>",
        "(f: () -> Int, `a b`: Pair<Int, Int>)",
    ])
    func mixedTypedParametersPreserveOrderAndComponents(destructured: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { acc: List<Pair<Int, Int>>, \(destructured) -> 0 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _)? = ast.arena.expr(lambdaID),
              case let .blockExpr(statements, _, _)? = ast.arena.expr(body),
              let declaration = statements.first,
              case let .destructuringDecl(names, _, initializer, _)? = ast.arena.expr(declaration),
              case let .nameRef(parameter, _)? = ast.arena.expr(initializer)
        else {
            Issue.record("Expected mixed typed lambda parameters")
            return
        }
        #expect(params.count == 2)
        #expect(params.first.map(ctx.interner.resolve) == "acc")
        #expect(params.last == parameter)
        #expect(statements.count == 1)
        #expect(names.map { $0.map(ctx.interner.resolve) } == ["f", "a b"])
        let annotations = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
        #expect(annotations.count == 2)
        #expect(annotations.first.flatMap { $0 } != nil)
        #expect((annotations.last.flatMap { $0 } != nil) == destructured.contains("):"))
    }
}
#endif
