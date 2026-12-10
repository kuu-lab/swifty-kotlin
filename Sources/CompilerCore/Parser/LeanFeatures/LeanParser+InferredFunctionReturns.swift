extension LeanParser {
    enum InferredFunctionReturnStartAction: UInt8 {
        case skip = 0
        case eager = 1
    }

    enum InferredFunctionReturnProbeAction: UInt8 {
        case keep = 0
        case rollback = 1
    }

    enum InferredFunctionReturnRecursionAction: UInt8 {
        case inactive = 0
        case deferOnly = 1
        case deferAndDiagnose = 2
    }

    private static let inferredFunctionReturnStartBinding =
        InferredFunctionReturnStartScalar(resolve: resolveFeatureSymbol)
    private static let inferredFunctionReturnProbeBinding =
        InferredFunctionReturnProbeScalar(resolve: resolveFeatureSymbol)
    private static let inferredFunctionReturnRecursionBinding =
        InferredFunctionReturnRecursionScalar(resolve: resolveFeatureSymbol)

    static func inferredFunctionReturnStart(
        isRegistered: Bool,
        isChecked: Bool,
        isChecking: Bool,
        isDeferred: Bool
    ) -> InferredFunctionReturnStartAction {
        let result = requireLeanResult(inferredFunctionReturnStartBinding?.call(InferredFunctionReturnStartInput(
            isRegistered: isRegistered ? 1 : 0,
            isChecked: isChecked ? 1 : 0,
            isChecking: isChecking ? 1 : 0,
            isDeferred: isDeferred ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnStartAction(rawValue: result.action))
    }

    static func inferredFunctionReturnProbe(
        hasError: Bool,
        hasRecursiveError: Bool
    ) -> InferredFunctionReturnProbeAction {
        let result = requireLeanResult(inferredFunctionReturnProbeBinding?.call(InferredFunctionReturnProbeInput(
            hasError: hasError ? 1 : 0,
            hasRecursiveError: hasRecursiveError ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnProbeAction(rawValue: result.action))
    }

    static func inferredFunctionReturnRecursion(
        isRegistered: Bool,
        isChecking: Bool,
        hasDuplicateDiagnostic: Bool
    ) -> InferredFunctionReturnRecursionAction {
        let result = requireLeanResult(inferredFunctionReturnRecursionBinding?.call(InferredFunctionReturnRecursionInput(
            isRegistered: isRegistered ? 1 : 0,
            isChecking: isChecking ? 1 : 0,
            hasDuplicateDiagnostic: hasDuplicateDiagnostic ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnRecursionAction(rawValue: result.action))
    }
}
