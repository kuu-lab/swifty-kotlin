enum LeanPublicAPIVisibility {
    enum PublishedAPIStatus: UInt8 {
        case unchecked = 0
        case absent = 1
        case present = 2
    }

    enum Action: UInt8 {
        case reject = 0
        case readPublishedAPI = 1
        case inheritOwner = 2
        case checkOwnerAllowingProtected = 3
    }

    private static let binding = PublicAPIVisibilityScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func next(
        visibility: Visibility,
        allowProtected: Bool,
        packageRestricted: Bool,
        inheritsOwner: Bool,
        publishedAPI: PublishedAPIStatus
    ) -> Action {
        let input = PublicAPIVisibilityInput(
            visibility: UInt8(visibility.rawValue),
            allowProtected: allowProtected ? 1 : 0,
            packageRestricted: packageRestricted ? 1 : 0,
            inheritsOwner: inheritsOwner ? 1 : 0,
            publishedAPI: publishedAPI.rawValue
        )
        guard let result = binding?.call(input), let action = Action(rawValue: result.action) else {
            preconditionFailure("Lean public API visibility is unavailable")
        }
        return action
    }
}
