import Foundation

public enum LeanInlineThrowRoutePlanner {
    public enum Kind: UInt64 {
        case other = 0
        case beginGuard = 1
        case endGuard = 2
        case callUnprotected = 3
        case virtualUnprotected = 4
        case rethrow = 5
    }

    public enum Action: UInt64 {
        case pass = 0
        case routeCall = 1
        case routeRethrow = 2
    }

    public static func plan(kinds: [Kind]) -> [Action] {
        if let raw = LeanParser.inlineThrowRoute(kinds: kinds.map(\.rawValue)),
           raw.count == kinds.count {
            return raw.map { requireLeanResult(Action(rawValue: $0)) }
        }
        preconditionFailure("LeanInlineThrowRoutePlanner did not return a valid result")
    }
}
