import Foundation

enum LeanInlineLambdaCapturePlanner {
    enum CaptureSource: UInt8, Equatable, Sendable {
        case expression
        case symbol
        case none
    }

    struct Decision: Equatable, Sendable {
        let captureSource: CaptureSource
        let captureCount: Int
        let packsEnvironment: Bool
    }

    static func decision(
        expressionCaptureCount: Int?,
        symbolCaptureCount: Int?,
        hasClosureParameter: Bool
    ) -> Decision? {
        guard let expressionCount = UInt64(exactly: expressionCaptureCount ?? 0),
              let symbolCount = UInt64(exactly: symbolCaptureCount ?? 0)
        else {
            return nil
        }
        let input = InlineLambdaCapturePlanInput(
            hasExpressionCaptureMap: expressionCaptureCount != nil,
            expressionCaptureCount: expressionCount,
            hasSymbolCaptureMap: symbolCaptureCount != nil,
            symbolCaptureCount: symbolCount,
            hasClosureParameter: hasClosureParameter
        )
        guard let result = LeanParser.runWordBatch([input])?.first,
              let source = CaptureSource(rawValue: result.captureSource),
              let captureCount = Int(exactly: result.captureCount)
        else {
            return nil
        }
        return Decision(
            captureSource: source,
            captureCount: captureCount,
            packsEnvironment: result.packEnvironment
        )
    }

    static func authoritativeDecision(
        expressionCaptureCount: Int?,
        symbolCaptureCount: Int?,
        hasClosureParameter: Bool
    ) -> Decision {
        requireLeanResult(decision(
            expressionCaptureCount: expressionCaptureCount,
            symbolCaptureCount: symbolCaptureCount,
            hasClosureParameter: hasClosureParameter
        ))
    }
}
