#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct WhenBranchBodyConsumedCountLeanTests {

    @Test
    func assignmentFallbackResumesAtTheNextEntryAndElse() throws {
        let source = """
        fun assign(subject: Int, input: Any, values: IntArray) {
            var result = 0
            when (subject) {
                1 -> result = ((input as Int)) 2 -> result += values[0] else -> result = (30)
            }
            println(result)
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "assign", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a function block")
            return
        }
        try #require(statements.count == 3)
        guard case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(statements[1]) else {
            Issue.record("Expected a when statement")
            return
        }
        try #require(branches.count == 2)
        let firstCondition = try #require(branches[0].conditions.first)
        let secondCondition = try #require(branches[1].conditions.first)
        let fallback = try #require(elseExpr)
        guard case .intLiteral(1, _) = ast.arena.expr(firstCondition),
              case .localAssign = ast.arena.expr(branches[0].body),
              case .intLiteral(2, _) = ast.arena.expr(secondCondition),
              case .compoundAssign(.plusAssign, _, _, _) = ast.arena.expr(branches[1].body),
              case let .localAssign(_, fallbackValue, _) = ast.arena.expr(fallback),
              case .intLiteral(30, _) = ast.arena.expr(fallbackValue),
              case .call = ast.arena.expr(statements[2])
        else {
            Issue.record("Expected both assignment entries, the else assignment, and the following call")
            return
        }
    }
}
#endif
