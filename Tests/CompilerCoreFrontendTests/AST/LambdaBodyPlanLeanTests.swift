@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaBodyPlanLeanTests {
    @Test
    func statementPlanKeepsLegacyProbeOrderForValVar() throws {
        let plan = try #require(LeanParser.lambdaBodyStatementProbePlan(
            startsValVar: true,
            diagnostics: nil,
            fallbackRange: nil
        ))
        #expect(plan.map(\.probe) == [
            .localFun, .localDecl, .valVarRecovery, .localAssign, .nominalDecl, .expression,
        ])
        #expect(plan.map(\.rollbackBeforeProbe) == [false, true, false, true, true, true])
        #expect(plan[2].requiresDiagnosticsChanged)
        #expect(plan.map(\.rejectOnFailure) == [false, false, true, false, false, false])
        #expect(plan.map(\.isPlainExpressionParse) == [false, false, false, false, false, true])
    }

    @Test
    func statementPlanOmitsValVarRecoveryOutsideValVar() throws {
        let plan = try #require(LeanParser.lambdaBodyStatementProbePlan(
            startsValVar: false,
            diagnostics: nil,
            fallbackRange: nil
        ))
        #expect(plan.map(\.probe) == [.localFun, .localDecl, .localAssign, .nominalDecl, .expression])
    }

    @Test(arguments: [
        (0, 0, LeanParser.BlockTailKind.missing, false, false, LeanParser.LambdaBodyBlockAction.rejectWithoutRollback, false),
        (1, 0, .missing, true, false, .rollbackAndReject, false),
        (1, 1, .other, true, true, .adoptExpression, true),
        (1, 1, .other, true, false, .rollbackAndReject, true),
        (1, 1, .localDecl, true, false, .adoptBlock, false),
        (1, 1, .callResultCompoundAssignment, true, false, .adoptBlock, false),
        (2, 2, .other, true, true, .adoptBlock, true),
        (2, 2, .indexedAssign, true, true, .adoptBlock, false),
    ])
    func blockPlanUsesTheFinalNodeKind(
        ranges: Int,
        statements: Int,
        lastKind: LeanParser.BlockTailKind,
        firstAtZero: Bool,
        plain: Bool,
        expectedAction: LeanParser.LambdaBodyBlockAction,
        expectedTrailing: Bool
    ) throws {
        let plan = try #require(LeanParser.lambdaBodyBlockPlan(
            rangeCount: ranges,
            statementCount: statements,
            lastKind: lastKind,
            firstRangeAtZero: firstAtZero,
            firstPlainExpression: plain,
            diagnostics: nil,
            fallbackRange: nil
        ))
        #expect(plan.action == expectedAction)
        #expect(plan.hasTrailingExpression == expectedTrailing)
        #expect(LeanParser.blockHasTrailingExpression(
            lastKind: lastKind, diagnostics: nil, fallbackRange: nil
        ) == expectedTrailing)
    }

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

    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(LambdaBodyPlanStatementInput(bytes: [0]))
        #expect(result != nil)
        #expect(result?.output.first == UInt64((result?.output.count ?? 1) - 1) / 5)
        let block = LeanParser.runWordBatch([LambdaBodyPlanBlockInput(
            rangeCount: 1, statementCount: 1, lastKind: LeanParser.BlockTailKind.other.rawValue,
            firstRangeAtZero: 1, firstPlainExpression: 1
        )])?.first
        #expect(block?.action == LeanParser.LambdaBodyBlockAction.adoptExpression.rawValue)
        #expect(block?.hasTrailingExpression == true)
    }

    @Test("Generated lambda body ranges scan resolves directly through the typed dispatch")
    func directGeneratedRangesScan() {
        // empty token stream -> no ranges, single count word
        let empty = LeanParser.runScan(LambdaBodyRangesInput(words: []))
        #expect(empty != nil)
        #expect(empty?.output == [0])
    }
}
