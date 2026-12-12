extension LeanParser {
    private static let jvmStaticWrapperLayoutBinding = JvmStaticWrapperLayoutScalar(resolve: resolveFeatureSymbol)
    private static let jvmStaticCallPlanBinding = JvmStaticCallPlanScalar(resolve: resolveFeatureSymbol)

    static func jvmStaticWrapperLayout(
        parameterCount: Int,
        valueParameterCount: Int,
        returnsUnit: Bool
    ) -> JvmStaticWrapperLayoutResult {
        guard let layout = jvmStaticWrapperLayoutBinding?.call(JvmStaticWrapperLayoutInput(
            parameterCount: UInt64(parameterCount),
            valueParameterCount: UInt64(valueParameterCount),
            returnsUnit: returnsUnit ? 1 : 0
        )) else {
            preconditionFailure("Lean @JvmStatic wrapper layout is unavailable")
        }
        return layout
    }

    static func jvmStaticCallPlan(
        isVirtual: Bool,
        dropsReceiver: Bool,
        hasArguments: Bool,
        canThrow: Bool,
        hasThrownResult: Bool,
        isSuperCall: Bool,
        hasQualifiedSuperType: Bool
    ) -> JvmStaticCallPlanResult {
        guard let plan = jvmStaticCallPlanBinding?.call(JvmStaticCallPlanInput(
            isVirtual: isVirtual ? 1 : 0,
            dropsReceiver: dropsReceiver ? 1 : 0,
            hasArguments: hasArguments ? 1 : 0,
            canThrow: canThrow ? 1 : 0,
            hasThrownResult: hasThrownResult ? 1 : 0,
            isSuperCall: isSuperCall ? 1 : 0,
            hasQualifiedSuperType: hasQualifiedSuperType ? 1 : 0
        )) else {
            preconditionFailure("Lean @JvmStatic call plan is unavailable")
        }
        return plan
    }
}
