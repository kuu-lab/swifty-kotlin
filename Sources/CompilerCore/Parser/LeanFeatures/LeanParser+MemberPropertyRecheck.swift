extension LeanParser {
    private static let memberPropertyRecheckBinding = MemberPropertyRecheckScalar(resolve: resolveFeatureSymbol)

    static func needsMemberPropertyRecheck(
        _ property: PropertyDecl,
        hasNestedClasses: Bool,
        diagnostics: DiagnosticEngine
    ) -> Bool {
        let input = MemberPropertyRecheckInput(
            hasGetter: property.getter == nil ? 0 : 1,
            hasInitializer: property.initializer == nil ? 0 : 1,
            hasDelegate: property.delegateExpression == nil ? 0 : 1,
            hasBackingField: property.explicitBackingField == nil ? 0 : 1,
            hasNestedClasses: hasNestedClasses ? 1 : 0
        )
        guard let result = memberPropertyRecheckBinding?.call(input) else {
            reportUnavailable(diagnostics, at: property.range)
            return false
        }
        return result.recheck == 1
    }
}
