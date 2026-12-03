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

    private typealias LambdaBodyPlanEntry = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let statementPlanEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_body_statement_plan", as: LambdaBodyPlanEntry.self
    )
    private static let blockActionEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_body_block_action", as: LambdaBodyPlanEntry.self
    )

    static func lambdaBodyStatementProbePlan(
        startsValVar: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> [LambdaBodyProbeStep]? {
        guard let entry = statementPlanEntry else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let input = [UInt64(startsValVar ? 1 : 0)]
        var output = [UInt64](repeating: 0, count: 32)
        let outputCapacity = output.count
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress, input.count, outputBuffer.baseAddress, outputCapacity)
            }
        }
        guard written > 0, written <= output.count else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let count = Int(output[0])
        guard count >= 0, written == 1 + count * 5 else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        var steps: [LambdaBodyProbeStep] = []
        steps.reserveCapacity(count)
        for index in 0..<count {
            let base = 1 + index * 5
            guard let probe = LambdaBodyProbe(rawValue: output[base]) else {
                reportUnavailable(diagnostics, at: fallbackRange)
                return nil
            }
            steps.append(LambdaBodyProbeStep(
                probe: probe,
                rollbackBeforeProbe: output[base + 1] != 0,
                requiresDiagnosticsChanged: output[base + 2] != 0,
                rejectOnFailure: output[base + 3] != 0,
                isPlainExpressionParse: output[base + 4] != 0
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
        guard let entry = blockActionEntry else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let input: [UInt64] = [
            UInt64(rangeCount), UInt64(statementCount),
            hasStatementOnlyBody ? 1 : 0,
            firstRangeAtZero ? 1 : 0,
            firstPlainExpression ? 1 : 0,
        ]
        var output: UInt64 = 0
        let written = input.withUnsafeBufferPointer { inputBuffer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                entry(inputBuffer.baseAddress, input.count, outputPointer, 1)
            }
        }
        guard written == 1, let action = LambdaBodyBlockAction(rawValue: output) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return action
    }
}
