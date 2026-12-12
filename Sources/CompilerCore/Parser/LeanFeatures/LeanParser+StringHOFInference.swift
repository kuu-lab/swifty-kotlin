struct StringHOFPlan {
    enum Kind: UInt8 {
        case overload = 1
        case zipWithNext = 2
        case windowed = 3
    }

    enum Parameters: UInt8 {
        case char = 0
        case indexedChar = 1
        case charPair = 2
        case charSequence = 3
    }

    enum LambdaResult: UInt8 {
        case boolean = 0
        case nullableAny = 1
        case any = 2
        case explicit = 3
    }

    enum Result: UInt8 {
        case int = 0
        case string = 1
        case list = 2
        case sequence = 3
    }

    enum Element: UInt8 {
        case none = 0
        case body = 1
        case nonNullBody = 2
        case explicit = 3
    }

    let kind: Kind
    let parameters: Parameters
    let lambdaResult: LambdaResult
    let result: Result
    let element: Element
    let refineLambdaArgument: Bool
    let replaceUnconstrainedResult: Bool
    let invalidTransformTypeArguments: Bool
}

extension LeanParser {
    static func stringHOFPlan(
        name: String,
        argumentCount: Int,
        isString: Bool,
        isStringLike: Bool,
        typeArgumentCount: Int,
        hasExplicitType: Bool,
        hasExpectedType: Bool
    ) -> StringHOFPlan? {
        let row = requireLeanResult(runScan(StringHOFInferenceInput(
            name: Array(name.utf8),
            argumentCount: UInt64(argumentCount),
            isString: isString,
            isStringLike: isStringLike,
            typeArgumentCount: UInt64(typeArgumentCount),
            hasExplicitType: hasExplicitType,
            hasExpectedType: hasExpectedType
        )))
        guard row.kind != 0 else { return nil }
        return StringHOFPlan(
            kind: requireLeanResult(StringHOFPlan.Kind(rawValue: row.kind)),
            parameters: requireLeanResult(StringHOFPlan.Parameters(rawValue: row.parameters)),
            lambdaResult: requireLeanResult(StringHOFPlan.LambdaResult(rawValue: row.lambdaResult)),
            result: requireLeanResult(StringHOFPlan.Result(rawValue: row.result)),
            element: requireLeanResult(StringHOFPlan.Element(rawValue: row.element)),
            refineLambdaArgument: row.refineLambdaArgument,
            replaceUnconstrainedResult: row.replaceUnconstrainedResult,
            invalidTransformTypeArguments: row.invalidTransformTypeArguments
        )
    }
}
