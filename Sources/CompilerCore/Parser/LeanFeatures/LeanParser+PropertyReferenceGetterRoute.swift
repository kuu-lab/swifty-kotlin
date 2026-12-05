import Foundation

extension LeanParser {
    private static let propertyReferenceGetterRouteScalar: PropertyReferenceGetterRouteScalar? = {
        PropertyReferenceGetterRouteScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceGetterRoute(
        cachedVirtualThunk: UInt8,
        virtualGetterAvailable: UInt8,
        sourceGetterAvailable: UInt8,
        externalGetterAvailable: UInt8
    ) -> UInt8? {
        propertyReferenceGetterRouteScalar?.call(
            PropertyReferenceGetterRouteInput(
                cachedVirtualThunk: cachedVirtualThunk,
                virtualGetterAvailable: virtualGetterAvailable,
                sourceGetterAvailable: sourceGetterAvailable,
                externalGetterAvailable: externalGetterAvailable
            )
        )?.tag
    }
}
