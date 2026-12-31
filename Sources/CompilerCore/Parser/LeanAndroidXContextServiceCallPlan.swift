package struct LeanAndroidXContextServiceCallPlan: Equatable {
    package enum ReceiverSource: Equatable {
        case none, providedValue, expression, implicitExtension

        fileprivate init(_ source: LeanBindings.AndroidXContextService.ReceiverSource) {
            switch source {
            case .none: self = .none
            case .providedValue: self = .providedValue
            case .expression: self = .expression
            case .implicitExtension: self = .implicitExtension
            }
        }
    }

    package enum CallError: Equatable {
        case none, missingReceiver, missingReifiedType

        fileprivate init(_ error: LeanBindings.AndroidXContextService.CallError) {
            switch error {
            case .none: self = .none
            case .missingReceiver: self = .missingReceiver
            case .missingReifiedType: self = .missingReifiedType
            }
        }
    }

    package let apply: Bool
    package let error: CallError
    package let receiverSource: ReceiverSource
    package let argumentCount: UInt64
    package let receiverFirst: Bool
    package let classTokenSecond: Bool
    package let usesExpressionType: Bool

    package static func plan(
        hasProvidedValue: Bool,
        hasReceiverExpression: Bool,
        hasImplicitExtension: Bool,
        hasReifiedType: Bool
    ) -> Self {
        let result = requireLeanResult(LeanParser.runWordBatch([AndroidXContextServiceCallPlanInput(
            hasProvidedValue: hasProvidedValue,
            hasReceiverExpression: hasReceiverExpression,
            hasImplicitExtension: hasImplicitExtension,
            hasReifiedType: hasReifiedType
        )])?.first)
        return Self(
            apply: result.apply,
            error: CallError(result.error),
            receiverSource: ReceiverSource(result.receiverSource),
            argumentCount: result.argumentCount,
            receiverFirst: result.receiverFirst,
            classTokenSecond: result.classTokenSecond,
            usesExpressionType: result.usesExpressionType
        )
    }
}
