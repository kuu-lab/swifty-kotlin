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
        guard let route = LeanParser.propertyReferenceGetterRoute(
            cachedVirtualThunk: cachedVirtualThunk,
            virtualGetterAvailable: virtualGetterAvailable,
            sourceGetterAvailable: sourceGetterAvailable,
            externalGetterAvailable: externalGetterAvailable
        ) else {
            preconditionFailure("LeanPropertyReferenceGetterRoutePlanner did not return a valid route")
        }
        return switch route {
        case .virtualThunk: .virtualThunk
        case .sourceGetter: .sourceGetter
        case .externalGetter: .externalGetter
        case .missing: .missing
        }
    }
}
