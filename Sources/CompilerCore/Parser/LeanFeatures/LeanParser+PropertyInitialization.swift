extension LeanParser {
    typealias PropertyInitializationDiagnostic = LeanBindings.PropertyInitialization.Diagnostic

    private static let propertyInitializationBinding =
        PropertyInitializationScalar(resolve: resolveFeatureSymbol)

    static func propertyInitializationDiagnostic(
        _ input: PropertyInitializationInput,
        usesBackingField: @autoclosure () -> Bool
    ) -> PropertyInitializationDiagnostic {
        guard let plan = propertyInitializationBinding?.call(input) else {
            preconditionFailure("Lean property initialization plan is unavailable")
        }
        return plan.scansBackingField && usesBackingField()
            ? plan.withBackingField
            : plan.withoutBackingField
    }
}
