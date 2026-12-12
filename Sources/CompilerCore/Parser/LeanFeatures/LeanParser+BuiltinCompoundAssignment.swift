extension LeanParser {
    private static let builtinCompoundAssignmentScalarBinding =
        BuiltinCompoundAssignmentScalar(resolve: resolveFeatureSymbol)

    static func builtinCompoundAssignmentDecision(
        _ input: BuiltinCompoundAssignmentInput
    ) -> BuiltinCompoundAssignmentResult? {
        builtinCompoundAssignmentScalarBinding?.call(input)
    }
}
