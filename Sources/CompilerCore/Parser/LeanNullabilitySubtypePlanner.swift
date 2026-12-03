import Foundation

public enum LeanNullabilitySubtypePlanner {
    public enum Tag: UInt64 {
        case nonNull = 0
        case nullable = 1
        case platformType = 2
    }

    public static func accepted(lhs: Tag, rhs: Tag) -> Bool {
        let flags = lhs.rawValue + (rhs.rawValue << 2)
        return requireLeanResult(LeanParser.nullabilitySubtypeDecision(flags: flags)) == 1
    }
}
