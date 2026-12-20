@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func topLevelSemicolonFilteringPreservesExpressionASTAndDiagnostics() throws {
        let (ast, context) = try buildASTModule(from: "val answer = if (true) { 1; 2 };")
        let arena = ast.arena
        let expression = ExprID(rawValue: Int32(try #require(arena.exprs.firstIndex { expression in
            if case .ifExpr = expression { return true }
            return false
        })))
        guard case let .ifExpr(condition, thenExpr, elseExpr, _) = arena.expr(expression),
              case .boolLiteral(true, _) = arena.expr(condition),
              case let .blockExpr(statements, trailing, _) = arena.expr(thenExpr) else {
            Issue.record("Expected an if expression with a block")
            return
        }
        let children = statements + [trailing].compactMap { $0 }
        let literals = children.compactMap { child -> Int64? in
            guard case let .intLiteral(value, _) = arena.expr(child) else { return nil }
            return value
        }
        #expect(elseExpr == nil)
        #expect(children.count == 2)
        #expect(literals == [1, 2])
        assertExpectedDiagnostics([], in: context.diagnostics.diagnostics)
    }

}
