extension LeanParser {
    typealias CoroutineBuilderBodySource = LeanBindings.CoroutineBuilderReturnPlan.BodySource
    typealias CoroutineBuilderReturnAction = LeanBindings.CoroutineBuilderReturnPlan.ReturnAction
    typealias DeferredReturnAction = LeanBindings.CoroutineBuilderReturnPlan.DeferredAction

    private static let coroutineBuilderReturnBinding = CoroutineBuilderReturnPlanScalar(resolve: resolveFeatureSymbol)
    private static let deferredReturnBinding = DeferredReturnPlanScalar(resolve: resolveFeatureSymbol)

    static func coroutineBuilderReturnPlan(
        launcherName: String,
        isLambdaLiteral: Bool,
        hasLambdaBodyType: Bool,
        hasFunctionValueReturnType: Bool
    ) -> (bodySource: CoroutineBuilderBodySource, action: CoroutineBuilderReturnAction) {
        guard let result = coroutineBuilderReturnBinding?.call(CoroutineBuilderReturnPlanInput(
            isAsync: launcherName == "async",
            isNullableTimeout: launcherName == "withTimeoutOrNull",
            isLambdaLiteral: isLambdaLiteral,
            hasLambdaBodyType: hasLambdaBodyType,
            hasFunctionValueReturnType: hasFunctionValueReturnType
        )) else {
            preconditionFailure("Lean coroutine builder return planning is unavailable")
        }
        return (result.bodySource, result.returnAction)
    }

    static func deferredReturnAction(
        parameterCount: Int, argumentCount: Int, hasElement: Bool
    ) -> DeferredReturnAction {
        guard let result = deferredReturnBinding?.call(DeferredReturnPlanInput(
            parameterCount: UInt64(parameterCount),
            argumentCount: UInt64(argumentCount),
            hasElement: hasElement
        )) else {
            preconditionFailure("Lean Deferred return planning is unavailable")
        }
        return result.action
    }
}
