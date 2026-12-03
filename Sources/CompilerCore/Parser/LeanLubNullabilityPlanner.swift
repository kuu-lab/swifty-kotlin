import Foundation

public enum LeanLubNullabilityPlanner {
    public static func shouldWrap(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        if let tag = LeanParser.lubNullabilityDecision(
            anyMarked: anyMarked ? 1 : 0, anyCapable: anyCapable ? 1 : 0, baseCapable: baseCapable ? 1 : 0
        ) {
            return tag == 1
        }
        return fallback(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
    }

    public static func fallback(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        if !anyMarked && !anyCapable { return false }
        if !anyMarked && baseCapable { return false }
        return true
    }
}
