extension LeanParser {
    enum CoroutineBuilderBodySource: UInt8 {
        case missing = 0
        case lambdaBody = 1
        case functionValue = 2
    }

    enum CoroutineBuilderReturnAction: UInt8 {
        case fallback = 0
        case body = 1
        case nullableBody = 2
        case deferred = 3
    }

    enum DeferredReturnAction: UInt8 {
        case fallback = 0
        case projectElement = 1
        case projectNullableAny = 2
    }

    private static let coroutineBuilderReturnBinding = CoroutineBuilderReturnPlanScalar(resolve: resolveFeatureSymbol)
    private static let deferredReturnBinding = DeferredReturnPlanScalar(resolve: resolveFeatureSymbol)

    static func coroutineBuilderReturnPlan(
        launcherName: String,
        isLambdaLiteral: Bool,
        hasLambdaBodyType: Bool,
        hasFunctionValueReturnType: Bool
    ) -> (bodySource: CoroutineBuilderBodySource, action: CoroutineBuilderReturnAction) {
        guard let result = coroutineBuilderReturnBinding?.call(CoroutineBuilderReturnPlanInput(
            isAsync: launcherName == "async" ? 1 : 0,
            isNullableTimeout: launcherName == "withTimeoutOrNull" ? 1 : 0,
            isLambdaLiteral: isLambdaLiteral ? 1 : 0,
            hasLambdaBodyType: hasLambdaBodyType ? 1 : 0,
            hasFunctionValueReturnType: hasFunctionValueReturnType ? 1 : 0
        )),
            let bodySource = CoroutineBuilderBodySource(rawValue: result.bodySource),
            let action = CoroutineBuilderReturnAction(rawValue: result.returnAction)
        else {
            preconditionFailure("Lean coroutine builder return planning is unavailable")
        }
        return (bodySource, action)
    }

    static func deferredReturnAction(
        parameterCount: Int, argumentCount: Int, hasElement: Bool
    ) -> DeferredReturnAction {
        guard let result = deferredReturnBinding?.call(DeferredReturnPlanInput(
            parameterCount: UInt64(parameterCount),
            argumentCount: UInt64(argumentCount),
            hasElement: hasElement ? 1 : 0
        )), let action = DeferredReturnAction(rawValue: result.action) else {
            preconditionFailure("Lean Deferred return planning is unavailable")
        }
        return action
    }
}
