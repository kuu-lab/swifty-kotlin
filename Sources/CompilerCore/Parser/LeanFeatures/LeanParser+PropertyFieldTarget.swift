extension LeanParser {
    enum PropertyFieldTargetPlan: UInt8 {
        case reject = 0
        case allow = 1
        case inspectAccessors = 2
    }

    private static let propertyFieldTargetBinding = PropertyFieldTargetScalar(resolve: resolveFeatureSymbol)

    static func propertyFieldTargetPlan(
        _ input: PropertyFieldTargetInput,
        diagnostics: DiagnosticEngine,
        at range: SourceRange
    ) -> PropertyFieldTargetPlan? {
        guard let tag = propertyFieldTargetBinding?.call(input)?.plan,
              let plan = PropertyFieldTargetPlan(rawValue: tag)
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return plan
    }
}
