enum LeanPrivateInternalAccess {
    private static let binding = PrivateInternalAccessScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func isAccessible(_ input: PrivateInternalAccessInput) -> Bool {
        guard let result = binding?.call(input) else {
            preconditionFailure("Lean private and internal visibility is unavailable")
        }
        return result.accessible
    }
}
