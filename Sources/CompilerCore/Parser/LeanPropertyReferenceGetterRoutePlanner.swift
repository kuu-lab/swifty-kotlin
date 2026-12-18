import Foundation

public enum LeanPropertyReferenceGetterRoutePlanner {
    public enum Route: UInt8, Equatable, Sendable {
        case virtualThunk = 0
        case sourceGetter = 1
        case externalGetter = 2
        case missing = 3
    }

    public static func authoritativeRoute(
        cachedVirtualThunk: Bool,
        virtualGetterAvailable: Bool,
        sourceGetterAvailable: Bool,
        externalGetterAvailable: Bool
    ) -> Route {
        guard let raw = LeanParser.propertyReferenceGetterRoute(
            cachedVirtualThunk: cachedVirtualThunk ? 1 : 0,
            virtualGetterAvailable: virtualGetterAvailable ? 1 : 0,
            sourceGetterAvailable: sourceGetterAvailable ? 1 : 0,
            externalGetterAvailable: externalGetterAvailable ? 1 : 0
        ), let route = Route(rawValue: raw) else {
            preconditionFailure("LeanPropertyReferenceGetterRoutePlanner did not return a valid route")
        }
        return route
    }
}
