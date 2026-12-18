import Foundation

extension LeanParser {
    private static let propertyReferenceGetterRouteScalar: PropertyReferenceGetterRouteScalar? = {
        PropertyReferenceGetterRouteScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceGetterRoute(
        cachedVirtualThunk: Bool,
        virtualGetterAvailable: Bool,
        sourceGetterAvailable: Bool,
        externalGetterAvailable: Bool
    ) -> LeanBindings.PropertyReferenceGetterRoute? {
        propertyReferenceGetterRouteScalar?.call(
            PropertyReferenceGetterRouteInput(
                cachedVirtualThunk: cachedVirtualThunk,
                virtualGetterAvailable: virtualGetterAvailable,
                sourceGetterAvailable: sourceGetterAvailable,
                externalGetterAvailable: externalGetterAvailable
            )
        )?.route
    }
}
