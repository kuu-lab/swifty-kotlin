extension LeanParser {
    typealias InferredPropertyPublication = LeanBindings.InferredPropertyPublication.Publication

    private static let inferredPropertyPublicationBinding = InferredPropertyPublicationScalar(
        resolve: resolveFeatureSymbol
    )

    static func inferredPropertyPublication(_ property: PropertyDecl) -> InferredPropertyPublication {
        let getterBody: LeanBindings.InferredPropertyPublication.AccessorBody = switch property.getter?.body {
        case .unit, nil: .absentOrUnit
        case .block: .block
        case .expr: .expression
        }
        let result = requireLeanResult(inferredPropertyPublicationBinding?.call(
            InferredPropertyPublicationInput(
                hasDeclaredType: property.type != nil,
                hasBackingField: property.explicitBackingField != nil,
                hasReceiver: property.receiverType != nil,
                hasDelegate: property.delegateExpression != nil,
                hasInitializer: property.initializer != nil,
                isVar: property.isVar,
                hasContextReceivers: !property.contextReceivers.isEmpty,
                hasTypeParameters: !property.typeParams.isEmpty,
                getterHasReturnType: property.getter?.returnType != nil,
                getterBody: getterBody,
                hasSetter: property.setter != nil,
                setterHasBody: property.setter.map { $0.body != .unit } == true
            )
        ))
        return result.publication
    }
}
