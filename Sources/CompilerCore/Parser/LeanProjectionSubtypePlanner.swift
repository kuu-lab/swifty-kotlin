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
        return requireLeanResult(LeanParser.projectionSubtypeDecision(
            lhs: UInt8(lhs.rawValue), rhs: UInt8(rhs.rawValue),
            oracleForward: forward ? 1 : 0, oracleBackward: backward ? 1 : 0
        )) == 1
    }
}
