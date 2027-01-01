package struct LeanAndroidXActivityViewModelCallPlan: Equatable {
    package enum ReceiverSource: Equatable {
        case none, providedValue, expression, implicitExtension

        fileprivate init(_ source: LeanBindings.AndroidXActivityViewModel.ReceiverSource) {
            switch source {
            case .none: self = .none
            case .providedValue: self = .providedValue
            case .expression: self = .expression
            case .implicitExtension: self = .implicitExtension
            }
        }
    }

    package enum CallError: Equatable {
        case none, missingReceiverOrReifiedType

        fileprivate init(_ error: LeanBindings.AndroidXActivityViewModel.CallError) {
            switch error {
            case .none: self = .none
            case .missingReceiverOrReifiedType: self = .missingReceiverOrReifiedType
            }
        }
    }

    package let apply: Bool
    package let error: CallError
    package let receiverSource: ReceiverSource
    package let copyProvidedFactory: Bool
    package let nullCheckFactory: Bool
    package let storeArgumentCount: UInt64
    package let lazyArgumentCount: UInt64
    package let receiverConversionFirst: Bool
    package let fallbackBeforeToken: Bool
    package let storeBeforeLazy: Bool

    package static func plan(
        hasProvidedValue: Bool,
        hasReceiverExpression: Bool,
        hasImplicitExtension: Bool,
        hasReifiedType: Bool,
        hasFactoryArgument: Bool
    ) -> Self {
        let result = requireLeanResult(LeanParser.runWordBatch([AndroidXActivityViewModelCallPlanInput(
            hasProvidedValue: hasProvidedValue,
            hasReceiverExpression: hasReceiverExpression,
            hasImplicitExtension: hasImplicitExtension,
            hasReifiedType: hasReifiedType,
            hasFactoryArgument: hasFactoryArgument
        )])?.first)
        return Self(
            apply: result.apply,
            error: CallError(result.error),
            receiverSource: ReceiverSource(result.receiverSource),
            copyProvidedFactory: result.copyProvidedFactory,
            nullCheckFactory: result.nullCheckFactory,
            storeArgumentCount: result.storeArgumentCount,
            lazyArgumentCount: result.lazyArgumentCount,
            receiverConversionFirst: result.receiverConversionFirst,
            fallbackBeforeToken: result.fallbackBeforeToken,
            storeBeforeLazy: result.storeBeforeLazy
        )
    }
}
