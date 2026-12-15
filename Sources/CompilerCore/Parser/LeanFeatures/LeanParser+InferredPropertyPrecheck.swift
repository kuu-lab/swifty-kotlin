extension LeanParser {
    typealias InferredPropertyProbe = LeanBindings.InferredPropertyPrecheck.Probe

    private static let inferredPropertyPrecheckBinding =
        InferredPropertyPrecheckScalar(resolve: resolveFeatureSymbol)

    static func inferredPropertyProbe(
        _ property: PropertyDecl,
        hasResolvedReceiver: Bool,
        isLazyDelegate: Bool
    ) -> InferredPropertyProbe {
        let getter: LeanBindings.InferredPropertyPrecheck.GetterShape = switch property.getter {
        case nil: .absent
        case let getter? where getter.body.isExpressionBody: .expression
        default: .other
        }
        let setter: LeanBindings.InferredPropertyPrecheck.SetterShape = switch property.setter?.body {
        case nil: .absent
        case .unit: .unit
        default: .body
        }
        let input = InferredPropertyPrecheckInput(
            hasDeclaredType: property.type != nil,
            hasBackingField: property.explicitBackingField != nil,
            hasReceiver: property.receiverType != nil,
            hasResolvedReceiver: hasResolvedReceiver,
            isVar: property.isVar,
            hasTypeParameters: !property.typeParams.isEmpty,
            hasContextReceivers: !property.contextReceivers.isEmpty,
            getter: getter,
            getterHasReturnType: property.getter?.returnType != nil,
            setter: setter,
            hasInitializer: property.initializer != nil,
            hasDelegate: property.delegateExpression != nil,
            isLazyDelegate: isLazyDelegate,
            hasDelegateParameters: !property.delegateBodyParams.isEmpty,
            hasDelegateExpressionBody: property.delegateBody?.isExpressionBody == true
        )
        return requireLeanResult(inferredPropertyPrecheckBinding?.call(input)).probe
    }
}
