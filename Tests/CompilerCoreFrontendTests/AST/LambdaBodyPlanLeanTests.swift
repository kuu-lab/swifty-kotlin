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
        (0, 0, false, false, false, LeanParser.LambdaBodyBlockAction.rejectWithoutRollback),
        (1, 0, false, true, false, .rollbackAndReject),
        (1, 1, false, true, true, .adoptExpression),
        (1, 1, false, true, false, .rollbackAndReject),
        (1, 1, true, true, true, .adoptBlock),
        (2, 1, false, true, true, .adoptBlock),
    ])
    func blockActionMatchesLegacyOutcomes(
        ranges: Int,
        statements: Int,
        statementOnly: Bool,
        firstAtZero: Bool,
        plain: Bool,
        expected: LeanParser.LambdaBodyBlockAction
    ) {
        #expect(LeanParser.lambdaBodyBlockAction(
            rangeCount: ranges,
            statementCount: statements,
            hasStatementOnlyBody: statementOnly,
            firstRangeAtZero: firstAtZero,
            firstPlainExpression: plain,
            diagnostics: nil,
            fallbackRange: nil
        ) == expected)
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
            rangeCount: 1, statementCount: 1, hasStatementOnly: 0, firstRangeAtZero: 1, firstPlainExpression: 1
        )])?.first
        #expect(block != nil)
        #expect((1...4).contains(block?.action ?? 0))
    }

    @Test("Generated lambda body ranges scan resolves directly through the typed dispatch")
    func directGeneratedRangesScan() {
        // empty token stream -> no ranges, single count word
        let empty = LeanParser.runScan(LambdaBodyRangesInput(words: []))
        #expect(empty != nil)
        #expect(empty?.output == [0])
    }
}
