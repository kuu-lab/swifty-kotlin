enum LeanPrivateInternalAccess {
    private static let binding = PrivateInternalAccessScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func isAccessible(_ input: PrivateInternalAccessInput) -> Bool {
        guard let result = binding?.call(input) else {
            preconditionFailure("Lean private and internal visibility is unavailable")
        }
        switch result.accessible {
        case 0:
            return false
        case 1:
            return true
        default:
            preconditionFailure("Invalid Lean private and internal visibility result")
        }
    }
}
