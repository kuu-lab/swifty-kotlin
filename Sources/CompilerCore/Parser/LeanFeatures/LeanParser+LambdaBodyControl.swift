import Foundation

enum LeanLambdaBodyStatementStage: UInt8, Equatable {
    case start = 0
    case localFunTried = 1
    case afterLocalFunRollback = 2
    case localDeclTried = 3
    case localDeclRollbackToFail = 4
    case afterLocalDeclRollback = 5
    case localAssignTried = 6
    case afterLocalAssignRollback = 7
    case nominalDeclTried = 8
    case afterNominalDeclRollback = 9
    case expressionTried = 10
    case done = 11
}

enum LeanLambdaBodyStatementAction: UInt64, Equatable {
    case invalid = 0
    case attemptLocalFun = 1
    case rollback = 2
    case acceptLocalFun = 3
    case attemptLocalDecl = 4
    case acceptLocalDecl = 5
    case acceptValVarRecovery = 6
    case fail = 7
    case attemptLocalAssign = 8
    case acceptLocalAssign = 9
    case attemptNominalDecl = 10
    case acceptNominalDecl = 11
    case attemptExpression = 12
    case acceptExpression = 13
}

enum LeanLambdaBodyPlan: UInt64, Equatable {
    case rejectEmptyRanges = 0
    case rollbackAndRejectEmptyStatements = 1
    case reuseSingleExpression = 2
    case rollbackAndRejectSingleExpression = 3
    case emitBlock = 4
}

extension LeanParser {
    private typealias LambdaBodyStatementStep = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias LambdaBodyPlanCall = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64

    private static let lambdaBodyStatementStepEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_body_statement_step", as: LambdaBodyStatementStep.self
    )
    private static let lambdaBodyPlanEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_body_plan", as: LambdaBodyPlanCall.self
    )

    static func lambdaBodyStatementStep(
        stage: LeanLambdaBodyStatementStage,
        attemptSucceeded: Bool,
        leadingValVar: Bool,
        recoveryNameAvailable: Bool,
        localDeclDiagnosticsChanged: Bool
    ) -> (LeanLambdaBodyStatementAction, LeanLambdaBodyStatementStage)? {
        guard let call = lambdaBodyStatementStepEntry else { return nil }
        let packed = call(
            stage.rawValue,
            attemptSucceeded ? 1 : 0,
            leadingValVar ? 1 : 0,
            recoveryNameAvailable ? 1 : 0,
            localDeclDiagnosticsChanged ? 1 : 0
        )
        let nextCode = packed / 256
        guard packed != UInt64.max,
              nextCode <= UInt64(UInt8.max),
              let action = LeanLambdaBodyStatementAction(rawValue: packed % 256),
              let next = LeanLambdaBodyStatementStage(rawValue: UInt8(nextCode))
        else {
            return nil
        }
        return (action, next)
    }

    static func lambdaBodyPlan(
        rangesEmpty: Bool,
        statementsEmpty: Bool,
        hasStatementOnlyBody: Bool,
        singleRangeAtZero: Bool,
        firstStatementPlain: Bool
    ) -> LeanLambdaBodyPlan? {
        guard let call = lambdaBodyPlanEntry else { return nil }
        let result = call(
            rangesEmpty ? 1 : 0,
            statementsEmpty ? 1 : 0,
            hasStatementOnlyBody ? 1 : 0,
            singleRangeAtZero ? 1 : 0,
            firstStatementPlain ? 1 : 0
        )
        guard result != UInt64.max else { return nil }
        return LeanLambdaBodyPlan(rawValue: result)
    }
}
