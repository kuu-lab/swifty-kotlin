#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LambdaBodyControlLeanMigrationTests {
    private enum Probe: Int, CaseIterable {
        case localFun
        case localDecl
        case localAssign
        case nominalDecl
        case expression
    }

    @Test
    func statementControlMatchesPreviousProbeOrderAndRollbackForEveryOutcome() throws {
        for outcomeMask in 0 ..< (1 << Probe.allCases.count) {
            var outcomes: [Probe: Bool] = [:]
            for probe in Probe.allCases {
                outcomes[probe] = outcomeMask & (1 << probe.rawValue) != 0
            }
            for factMask in 0 ..< 8 {
                let leadingValVar = factMask & 1 != 0
                let recoveryNameAvailable = factMask & 2 != 0
                let localDeclDiagnosticsChanged = factMask & 4 != 0
                let expected = previousStatementControlEvents(
                    outcomes: outcomes,
                    leadingValVar: leadingValVar,
                    recoveryNameAvailable: recoveryNameAvailable,
                    localDeclDiagnosticsChanged: localDeclDiagnosticsChanged
                )
                let actual = try leanStatementControlEvents(
                    outcomes: outcomes,
                    leadingValVar: leadingValVar,
                    recoveryNameAvailable: recoveryNameAvailable,
                    localDeclDiagnosticsChanged: localDeclDiagnosticsChanged
                )
                #expect(
                    actual == expected,
                    Comment(rawValue: "outcomes=\(outcomeMask) facts=\(factMask): actual=\(actual) expected=\(expected)")
                )
            }
        }
    }

    @Test
    func bodyPlanMatchesPreviousAdoptionForEveryFactCombination() throws {
        for mask in 0 ..< 32 {
            let rangesEmpty = mask & 1 != 0
            let statementsEmpty = mask & 2 != 0
            let hasStatementOnlyBody = mask & 4 != 0
            let singleRangeAtZero = mask & 8 != 0
            let firstStatementPlain = mask & 16 != 0
            let expected = previousBodyPlan(
                rangesEmpty: rangesEmpty,
                statementsEmpty: statementsEmpty,
                hasStatementOnlyBody: hasStatementOnlyBody,
                singleRangeAtZero: singleRangeAtZero,
                firstStatementPlain: firstStatementPlain
            )
            let actual = LeanParser.lambdaBodyPlan(
                rangesEmpty: rangesEmpty,
                statementsEmpty: statementsEmpty,
                hasStatementOnlyBody: hasStatementOnlyBody,
                singleRangeAtZero: singleRangeAtZero,
                firstStatementPlain: firstStatementPlain
            )
            #expect(actual?.rawValue == expected, Comment(rawValue: "facts=\(mask)"))
        }
    }

    @Test
    func plainSingleLambdaExpressionIsReusedWhileLeadingEmptyStatementEmitsBlock() throws {
        let (ast, context) = try buildASTModule(from: """
        fun plain() = { 42 }
        fun separated() = { ; 42 }
        """, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.isEmpty)

        var plainBody: ExprID?
        var separatedBody: ExprID?
        for expr in ast.arena.exprs {
            guard case let .lambdaLiteral(_, body, _, _) = expr else { continue }
            if plainBody == nil {
                plainBody = body
            } else if separatedBody == nil {
                separatedBody = body
            }
        }
        guard case .intLiteral(42, _) = ast.arena.expr(try #require(plainBody)) else {
            Issue.record("Expected the plain lambda body probe to be reused as the single expression")
            return
        }
        guard case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(try #require(separatedBody)),
              statements.isEmpty,
              let trailingExpr,
              case .intLiteral(42, _) = ast.arena.expr(trailingExpr)
        else {
            Issue.record("Expected the leading empty statement to keep the lambda body as a block")
            return
        }
    }

    private func previousStatementControlEvents(
        outcomes: [Probe: Bool],
        leadingValVar: Bool,
        recoveryNameAvailable: Bool,
        localDeclDiagnosticsChanged: Bool
    ) -> [UInt64] {
        var events: [UInt64] = []
        func attempt(_ probe: Probe, as action: LeanLambdaBodyStatementAction) -> Bool {
            events.append(action.rawValue)
            return outcomes[probe] == true
        }
        if attempt(.localFun, as: .attemptLocalFun) {
            events.append(LeanLambdaBodyStatementAction.acceptLocalFun.rawValue)
            return events
        }
        events.append(LeanLambdaBodyStatementAction.rollback.rawValue)
        if attempt(.localDecl, as: .attemptLocalDecl) {
            events.append(LeanLambdaBodyStatementAction.acceptLocalDecl.rawValue)
            return events
        }
        if leadingValVar && localDeclDiagnosticsChanged {
            if recoveryNameAvailable {
                events.append(LeanLambdaBodyStatementAction.acceptValVarRecovery.rawValue)
                return events
            }
            events.append(LeanLambdaBodyStatementAction.rollback.rawValue)
            events.append(LeanLambdaBodyStatementAction.fail.rawValue)
            return events
        }
        events.append(LeanLambdaBodyStatementAction.rollback.rawValue)
        if attempt(.localAssign, as: .attemptLocalAssign) {
            events.append(LeanLambdaBodyStatementAction.acceptLocalAssign.rawValue)
            return events
        }
        events.append(LeanLambdaBodyStatementAction.rollback.rawValue)
        if attempt(.nominalDecl, as: .attemptNominalDecl) {
            events.append(LeanLambdaBodyStatementAction.acceptNominalDecl.rawValue)
            return events
        }
        events.append(LeanLambdaBodyStatementAction.rollback.rawValue)
        if attempt(.expression, as: .attemptExpression) {
            events.append(LeanLambdaBodyStatementAction.acceptExpression.rawValue)
        } else {
            events.append(LeanLambdaBodyStatementAction.fail.rawValue)
        }
        return events
    }

    private func leanStatementControlEvents(
        outcomes: [Probe: Bool],
        leadingValVar: Bool,
        recoveryNameAvailable: Bool,
        localDeclDiagnosticsChanged: Bool
    ) throws -> [UInt64] {
        var events: [UInt64] = []
        var stage = LeanLambdaBodyStatementStage.start
        var attemptSucceeded = false
        for _ in 0 ..< 32 {
            let (action, nextStage) = try #require(LeanParser.lambdaBodyStatementStep(
                stage: stage,
                attemptSucceeded: attemptSucceeded,
                leadingValVar: leadingValVar,
                recoveryNameAvailable: recoveryNameAvailable,
                localDeclDiagnosticsChanged: localDeclDiagnosticsChanged
            ))
            events.append(action.rawValue)
            stage = nextStage
            switch action {
            case .attemptLocalFun:
                attemptSucceeded = outcomes[.localFun] == true
            case .attemptLocalDecl:
                attemptSucceeded = outcomes[.localDecl] == true
            case .attemptLocalAssign:
                attemptSucceeded = outcomes[.localAssign] == true
            case .attemptNominalDecl:
                attemptSucceeded = outcomes[.nominalDecl] == true
            case .attemptExpression:
                attemptSucceeded = outcomes[.expression] == true
            case .rollback:
                attemptSucceeded = false
            case .acceptLocalFun, .acceptLocalDecl, .acceptValVarRecovery, .acceptLocalAssign,
                 .acceptNominalDecl, .acceptExpression, .fail:
                return events
            case .invalid:
                Issue.record("Lean returned an invalid lambda-body statement action")
                return events
            }
        }
        Issue.record("Lean lambda-body statement control did not terminate")
        return events
    }

    private func previousBodyPlan(
        rangesEmpty: Bool,
        statementsEmpty: Bool,
        hasStatementOnlyBody: Bool,
        singleRangeAtZero: Bool,
        firstStatementPlain: Bool
    ) -> UInt64 {
        if rangesEmpty { return LeanLambdaBodyPlan.rejectEmptyRanges.rawValue }
        if statementsEmpty { return LeanLambdaBodyPlan.rollbackAndRejectEmptyStatements.rawValue }
        if singleRangeAtZero, !hasStatementOnlyBody {
            return firstStatementPlain
                ? LeanLambdaBodyPlan.reuseSingleExpression.rawValue
                : LeanLambdaBodyPlan.rollbackAndRejectSingleExpression.rawValue
        }
        return LeanLambdaBodyPlan.emitBlock.rawValue
    }
}
#endif
