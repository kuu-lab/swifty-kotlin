import Foundation

extension LeanParser {
    enum LambdaBodyProbe: UInt64 {
        case localFun = 1
        case localDecl = 2
        case valVarRecovery = 3
        case localAssign = 4
        case nominalDecl = 5
        case expression = 6
    }

    struct LambdaBodyProbeStep {
        let probe: LambdaBodyProbe
        let rollbackBeforeProbe: Bool
        let requiresDiagnosticsChanged: Bool
        let rejectOnFailure: Bool
        let isPlainExpressionParse: Bool
    }

    enum BlockTailKind: UInt8 {
        case missing = 0
        case other = 1
        case localDecl = 2
        case localFunDecl = 3
        case localNominalDecl = 4
        case localAssign = 5
        case memberAssign = 6
        case safeMemberAssign = 7
        case indexedAssign = 8
        case compoundAssign = 9
        case indexedCompoundAssign = 10
        case memberCompoundAssign = 11
        case callResultCompoundAssignment = 12
        case destructuringDecl = 13
    }

    private static let blockTrailingExpressionScalar = BlockTrailingExpressionScalar(resolve: resolveFeatureSymbol)

    static func blockHasTrailingExpression(
        lastKind: BlockTailKind,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> Bool? {
        guard let result = blockTrailingExpressionScalar?.call(BlockTrailingExpressionInput(kind: lastKind.rawValue)) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return result.hasTrailingExpression == 1
    }

    enum LambdaBodyBlockAction: UInt8 {
        case rejectWithoutRollback = 1
        case rollbackAndReject = 2
        case adoptExpression = 3
        case adoptBlock = 4
    }

    static func lambdaBodyStatementProbePlan(
        startsValVar: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> [LambdaBodyProbeStep]? {
        guard let result = runScan(LambdaBodyPlanStatementInput(bytes: [startsValVar ? 1 : 0])) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let words = result.output
        guard let rawCount = words.first, rawCount <= UInt64(Int.max) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let count = Int(rawCount)
        guard count >= 0, words.count == 1 + count * 5 else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        var steps: [LambdaBodyProbeStep] = []
        steps.reserveCapacity(count)
        for index in 0..<count {
            let base = 1 + index * 5
            guard let probe = LambdaBodyProbe(rawValue: words[base]) else {
                reportUnavailable(diagnostics, at: fallbackRange)
                return nil
            }
            steps.append(LambdaBodyProbeStep(
                probe: probe,
                rollbackBeforeProbe: words[base + 1] != 0,
                requiresDiagnosticsChanged: words[base + 2] != 0,
                rejectOnFailure: words[base + 3] != 0,
                isPlainExpressionParse: words[base + 4] != 0
            ))
        }
        return steps
    }

    static func lambdaBodyBlockPlan(
        rangeCount: Int,
        statementCount: Int,
        lastKind: BlockTailKind,
        firstRangeAtZero: Bool,
        firstPlainExpression: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> (action: LambdaBodyBlockAction, hasTrailingExpression: Bool)? {
        guard let result = runWordBatch([LambdaBodyPlanBlockInput(
            rangeCount: UInt64(rangeCount),
            statementCount: UInt64(statementCount),
            lastKind: lastKind.rawValue,
            firstRangeAtZero: firstRangeAtZero ? 1 : 0,
            firstPlainExpression: firstPlainExpression ? 1 : 0
        )])?.first else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        guard let action = LambdaBodyBlockAction(rawValue: result.action) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return (action, result.hasTrailingExpression)
    }
}
