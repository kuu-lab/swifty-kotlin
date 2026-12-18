#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct WhenBranchBodyEndLeanTests {

    @Test
    func nestedWhenBranchesStillParse() throws {
        let source = """
        fun choose(x: Int): Int = when (x) {
            1 -> x as Int
            2 -> x + 1
            else if x > 0 -> x
            else -> 0
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "choose", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected choose to keep a complete when expression body")
            return
        }
        #expect(branches.count == 3)
        #expect(elseExpr != nil)
    }
}
#endif
