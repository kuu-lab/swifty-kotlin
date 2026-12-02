import Foundation

public enum LeanProjectionSubtypePlanner {
    public enum Kind: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case invalid = 4
    }

    public static func accepted(
        lhs: Kind, rhs: Kind, forward: Bool, backward: Bool
    ) -> Bool {
        var flags = lhs.rawValue + (rhs.rawValue << 3)
        if forward { flags += 64 }
        if backward { flags += 128 }
        if let raw = LeanParser.projectionSubtypeDecision(flags: flags) {
            return raw == 1
        }
        return fallback(lhs: lhs, rhs: rhs, forward: forward, backward: backward)
    }

    public static func fallback(lhs: Kind, rhs: Kind, forward: Bool, backward: Bool) -> Bool {
        if rhs == .star { return lhs != .invalid }
        if rhs == .invalid { return false }
        if lhs == .star || lhs == .invalid { return false }
        switch (lhs, rhs) {
        case (.invariant, .invariant): return forward && backward
        case (.invariant, .out): return forward
        case (.invariant, .in): return backward
        case (.out, .out): return forward
        case (.in, .in): return backward
        default: return false
        }
    }
}
