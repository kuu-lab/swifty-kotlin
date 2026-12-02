import Foundation

public enum LeanLubNullabilityPlanner {
    public static func shouldWrap(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        var flags: UInt64 = 0
        if anyMarked { flags += 1 }
        if anyCapable { flags += 2 }
        if baseCapable { flags += 4 }
        if let raw = LeanParser.lubNullabilityDecision(flags: flags) {
            return raw == 1
        }
        return fallback(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable)
    }

    public static func fallback(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        if !anyMarked && !anyCapable { return false }
        if !anyMarked && baseCapable { return false }
        return true
    }
}
