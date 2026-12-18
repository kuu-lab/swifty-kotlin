import Foundation

public enum LeanPropertyReferenceInterfaceRegistrationPlanner {
    public enum Route: UInt8, Equatable, Sendable {
        case omitted = 0
        case getterItableBridge = 1
        case getterErasedStringBridge = 2
        case setterItableBridge = 3
        case getDelegateItableBridge = 4
    }

    public static func route(
        methodName: String,
        setterAvailable: Bool,
        implementationReturnsString: Bool,
        interfaceSignatureAvailable: Bool
    ) -> Route {
        let methodKind: UInt8 = switch methodName {
        case "get": 1
        case "invoke": 2
        case "set": 3
        case "getDelegate": 4
        default: 0
        }
        guard let raw = LeanParser.propertyReferenceInterfaceRegistration(
            methodKind: methodKind,
            setterAvailable: setterAvailable ? 1 : 0,
            implementationReturnsString: implementationReturnsString ? 1 : 0,
            interfaceSignatureAvailable: interfaceSignatureAvailable ? 1 : 0
        ), let route = Route(rawValue: raw) else {
            preconditionFailure("LeanPropertyReferenceInterfaceRegistrationPlanner returned an invalid route")
        }
        return route
    }
}
