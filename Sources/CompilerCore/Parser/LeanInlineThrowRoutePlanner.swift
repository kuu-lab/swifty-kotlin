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
        let words = [UInt64(kinds.count)] + kinds.map(\.rawValue)
        if let result = LeanParser.runScan(InlineThrowRouteInput(words: words)),
           result.valid != 0, result.actions.count == kinds.count {
            return result.actions.map { Action(rawValue: $0) ?? .pass }
        }
        return fallback(kinds: kinds)
    }

    private static func fallback(kinds: [Kind]) -> [Action] {
        var depth = 0
        return kinds.map { kind in
            let action: Action
            switch kind {
            case .beginGuard:
                depth += 1
                action = .pass
            case .endGuard:
                depth -= 1
                action = .pass
            case .callUnprotected, .virtualUnprotected:
                action = depth == 0 ? .routeCall : .pass
            case .rethrow:
                action = depth == 0 ? .routeRethrow : .pass
            case .other:
                action = .pass
            }
            return action
        }
    }
}
