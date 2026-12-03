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
        if let tag = LeanParser.projectionSubtypeDecision(
            lhs: UInt8(lhs.rawValue), rhs: UInt8(rhs.rawValue),
            oracleForward: forward ? 1 : 0, oracleBackward: backward ? 1 : 0
        ) {
            return tag == 1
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
