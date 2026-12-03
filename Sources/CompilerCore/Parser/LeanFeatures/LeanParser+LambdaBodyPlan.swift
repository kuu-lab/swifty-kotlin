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

    enum LambdaBodyBlockAction: UInt64 {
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

    static func lambdaBodyBlockAction(
        rangeCount: Int,
        statementCount: Int,
        hasStatementOnlyBody: Bool,
        firstRangeAtZero: Bool,
        firstPlainExpression: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> LambdaBodyBlockAction? {
        guard let result = runWordBatch([LambdaBodyPlanBlockInput(
            rangeCount: UInt64(rangeCount),
            statementCount: UInt64(statementCount),
            hasStatementOnly: hasStatementOnlyBody ? 1 : 0,
            firstRangeAtZero: firstRangeAtZero ? 1 : 0,
            firstPlainExpression: firstPlainExpression ? 1 : 0
        )])?.first else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        guard let action = LambdaBodyBlockAction(rawValue: UInt64(result.action)) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return action
    }
}
