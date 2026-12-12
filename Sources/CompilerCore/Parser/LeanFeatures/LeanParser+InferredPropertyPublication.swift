extension LeanParser {
    enum InferredPropertyPublication: UInt8 {
        case ineligible = 0
        case getter = 1
        case initializer = 2
    }

    private static let inferredPropertyPublicationBinding = InferredPropertyPublicationScalar(
        resolve: resolveFeatureSymbol
    )

    static func inferredPropertyPublication(_ property: PropertyDecl) -> InferredPropertyPublication {
        let getterBody: UInt8 = switch property.getter?.body {
        case .unit, nil: 0
        case .block: 1
        case .expr: 2
        }
        let result = requireLeanResult(inferredPropertyPublicationBinding?.call(
            InferredPropertyPublicationInput(
                hasDeclaredType: property.type != nil ? 1 : 0,
                hasBackingField: property.explicitBackingField != nil ? 1 : 0,
                hasReceiver: property.receiverType != nil ? 1 : 0,
                hasDelegate: property.delegateExpression != nil ? 1 : 0,
                hasInitializer: property.initializer != nil ? 1 : 0,
                isVar: property.isVar ? 1 : 0,
                hasContextReceivers: property.contextReceivers.isEmpty ? 0 : 1,
                hasTypeParameters: property.typeParams.isEmpty ? 0 : 1,
                getterHasReturnType: property.getter?.returnType != nil ? 1 : 0,
                getterBody: getterBody,
                hasSetter: property.setter != nil ? 1 : 0,
                setterHasBody: property.setter.map { $0.body != .unit } == true ? 1 : 0
            )
        ))
        return requireLeanResult(InferredPropertyPublication(rawValue: result.tag))
    }
}
