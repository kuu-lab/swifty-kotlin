extension LeanParser {
    private static let memberPropertyRecheckBinding = MemberPropertyRecheckScalar(resolve: resolveFeatureSymbol)

    static func needsMemberPropertyRecheck(
        _ property: PropertyDecl,
        hasNestedClasses: Bool,
        diagnostics: DiagnosticEngine
    ) -> Bool {
        let input = MemberPropertyRecheckInput(
            hasGetter: property.getter != nil,
            hasInitializer: property.initializer != nil,
            hasDelegate: property.delegateExpression != nil,
            hasBackingField: property.explicitBackingField != nil,
            hasNestedClasses: hasNestedClasses
        )
        guard let result = memberPropertyRecheckBinding?.call(input) else {
            reportUnavailable(diagnostics, at: property.range)
            return false
        }
        return result.recheck
    }
}
