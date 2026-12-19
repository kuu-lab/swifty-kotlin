@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaBodyPlanLeanTests {

    @Test
    func lambdaBodiesKeepStatementAndTrailingExpressionShape() throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun demo() = { val a = 1; a + 1 }",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let lambdaID = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        guard case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(ExprID(rawValue: Int32(lambdaID))),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected a block lambda body")
            return
        }
        #expect(statements.count == 1)
        #expect(trailingExpr != nil)
    }

}
