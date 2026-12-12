extension LeanParser {
    enum FunctionValueSAMWrapperPlan: UInt8 {
        case noWrapper = 0
        case direct = 1
        case nullPreserving = 2
    }

    private static let functionValueSAMWrapperScalarBinding = FunctionValueSAMWrapperScalar(
        resolve: resolveFeatureSymbol
    )

    static func functionValueSAMWrapperPlan(
        source: Nullability,
        target: Nullability,
        hasInvoke: Bool
    ) -> FunctionValueSAMWrapperPlan? {
        guard let result = functionValueSAMWrapperScalarBinding?.call(FunctionValueSAMWrapperInput(
            sourceCanBeNull: source == .nonNull ? 0 : 1,
            targetCanBeNull: target == .nonNull ? 0 : 1,
            hasInvoke: hasInvoke ? 1 : 0
        )) else { return nil }
        return FunctionValueSAMWrapperPlan(rawValue: result.planCode)
    }
}
