extension LeanParser {
    typealias PropertyFieldTargetPlan = LeanBindings.PropertyFieldTarget.Plan

    private static let propertyFieldTargetBinding = PropertyFieldTargetScalar(resolve: resolveFeatureSymbol)

    static func propertyFieldTargetPlan(
        _ input: PropertyFieldTargetInput,
        diagnostics: DiagnosticEngine,
        at range: SourceRange
    ) -> PropertyFieldTargetPlan? {
        guard let plan = propertyFieldTargetBinding?.call(input)?.plan else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return plan
    }
}
