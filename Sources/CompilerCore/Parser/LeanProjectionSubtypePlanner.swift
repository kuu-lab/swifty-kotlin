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
        return requireLeanResult(LeanParser.projectionSubtypeDecision(flags: flags)) == 1
    }
}
