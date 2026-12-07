extension LeanParser {
    enum DiagnosticOverflowAction: UInt8 {
        case create = 0
        case discard = 1
        case promote = 2
    }

    private static let diagnosticOverflowBinding = DiagnosticOverflowScalar(resolve: resolveFeatureSymbol)

    static func diagnosticOverflowAction(
        existing: DiagnosticSeverity?,
        dropped: DiagnosticSeverity
    ) -> DiagnosticOverflowAction {
        let input = DiagnosticOverflowInput(
            hasNotice: existing == nil ? 0 : 1,
            noticeIsError: existing == .error ? 1 : 0,
            droppedIsError: dropped == .error ? 1 : 0
        )
        guard let result = diagnosticOverflowBinding?.call(input),
              let action = DiagnosticOverflowAction(rawValue: result.action)
        else {
            preconditionFailure("Lean diagnostic overflow policy did not return a valid action")
        }
        return action
    }
}
