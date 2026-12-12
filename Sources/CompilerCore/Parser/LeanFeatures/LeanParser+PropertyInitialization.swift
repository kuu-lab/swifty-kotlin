extension LeanParser {
    enum PropertyInitializationDiagnostic: UInt8 {
        case none = 0
        case extensionNeedsAccessors = 1
        case mustInitialize = 2
        case interfaceBackingField = 3
        case mustInitializeOrBeAbstract = 4
    }

    private static let propertyInitializationBinding =
        PropertyInitializationScalar(resolve: resolveFeatureSymbol)

    static func propertyInitializationDiagnostic(
        _ input: PropertyInitializationInput,
        usesBackingField: @autoclosure () -> Bool
    ) -> PropertyInitializationDiagnostic {
        guard let plan = propertyInitializationBinding?.call(input) else {
            preconditionFailure("Lean property initialization plan is unavailable")
        }
        let code = plan.scansBackingField != 0 && usesBackingField()
            ? plan.withBackingField
            : plan.withoutBackingField
        guard let diagnostic = PropertyInitializationDiagnostic(rawValue: code) else {
            preconditionFailure("Invalid property initialization diagnostic from Lean")
        }
        return diagnostic
    }
}
