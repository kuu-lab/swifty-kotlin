enum LeanPublicAPIVisibility {
    typealias PublishedAPIStatus = LeanBindings.Runtime.PublicAPIVisibility.PublishedAPIStatus
    typealias Action = LeanBindings.Runtime.PublicAPIVisibility.Action

    private static let binding = PublicAPIVisibilityScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func next(
        visibility: Visibility,
        allowProtected: Bool,
        packageRestricted: Bool,
        inheritsOwner: Bool,
        publishedAPI: PublishedAPIStatus
    ) -> Action {
        let declVisibility: LeanBindings.Runtime.PublicAPIVisibility.DeclVisibility = switch visibility {
        case .public: .publicDecl
        case .private: .privateDecl
        case .internal: .internalDecl
        case .protected: .protectedDecl
        }
        let input = PublicAPIVisibilityInput(
            visibility: declVisibility,
            allowProtected: allowProtected,
            packageRestricted: packageRestricted,
            inheritsOwner: inheritsOwner,
            publishedAPI: publishedAPI
        )
        guard let result = binding?.call(input) else {
            preconditionFailure("Lean public API visibility is unavailable")
        }
        return result.action
    }
}
