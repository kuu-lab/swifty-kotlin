extension LeanParser {
    enum InferredPropertyProbe: UInt8 {
        case skip = 0
        case getter = 1
        case extensionGetter = 2
        case initializer = 3
        case lazyBody = 4
    }

    private static let inferredPropertyPrecheckBinding =
        InferredPropertyPrecheckScalar(resolve: resolveFeatureSymbol)

    static func inferredPropertyProbe(
        _ property: PropertyDecl,
        hasResolvedReceiver: Bool,
        isLazyDelegate: Bool
    ) -> InferredPropertyProbe {
        let getter: UInt8 = switch property.getter {
        case nil: 0
        case let getter? where getter.body.isExpressionBody: 1
        default: 2
        }
        let setter: UInt8 = switch property.setter?.body {
        case nil: 0
        case .unit: 1
        default: 2
        }
        let input = InferredPropertyPrecheckInput(
            hasDeclaredType: property.type != nil ? 1 : 0,
            hasBackingField: property.explicitBackingField != nil ? 1 : 0,
            hasReceiver: property.receiverType != nil ? 1 : 0,
            hasResolvedReceiver: hasResolvedReceiver ? 1 : 0,
            isVar: property.isVar ? 1 : 0,
            hasTypeParameters: property.typeParams.isEmpty ? 0 : 1,
            hasContextReceivers: property.contextReceivers.isEmpty ? 0 : 1,
            getter: getter,
            getterHasReturnType: property.getter?.returnType != nil ? 1 : 0,
            setter: setter,
            hasInitializer: property.initializer != nil ? 1 : 0,
            hasDelegate: property.delegateExpression != nil ? 1 : 0,
            isLazyDelegate: isLazyDelegate ? 1 : 0,
            hasDelegateParameters: property.delegateBodyParams.isEmpty ? 0 : 1,
            hasDelegateExpressionBody: property.delegateBody?.isExpressionBody == true ? 1 : 0
        )
        let result = requireLeanResult(inferredPropertyPrecheckBinding?.call(input))
        return requireLeanResult(InferredPropertyProbe(rawValue: result.probe))
    }
}
