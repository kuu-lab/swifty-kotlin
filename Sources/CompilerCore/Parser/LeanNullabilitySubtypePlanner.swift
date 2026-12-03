import Foundation

public enum LeanNullabilitySubtypePlanner {
    public enum Tag: UInt64 {
        case nonNull = 0
        case nullable = 1
        case platformType = 2
    }

    public static func accepted(lhs: Tag, rhs: Tag) -> Bool {
        if let tag = LeanParser.nullabilitySubtypeDecision(lhs: UInt8(lhs.rawValue), rhs: UInt8(rhs.rawValue)) {
            return tag == 1
        }
        return fallback(lhs: lhs, rhs: rhs)
    }

    public static func fallback(lhs: Tag, rhs: Tag) -> Bool {
        if lhs == rhs { return true }
        if lhs == .nonNull, rhs == .nullable { return true }
        if lhs == .platformType { return true }
        if rhs == .platformType { return true }
        return false
    }
}
