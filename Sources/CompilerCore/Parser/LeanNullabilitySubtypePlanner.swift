import Foundation

public enum LeanNullabilitySubtypePlanner {
    public enum Tag: UInt64 {
        case nonNull = 0
        case nullable = 1
        case platformType = 2
    }

    public static func accepted(lhs: Tag, rhs: Tag) -> Bool {
        return requireLeanResult(LeanParser.nullabilitySubtypeDecision(lhs: UInt8(lhs.rawValue), rhs: UInt8(rhs.rawValue))) == 1
    }
}
