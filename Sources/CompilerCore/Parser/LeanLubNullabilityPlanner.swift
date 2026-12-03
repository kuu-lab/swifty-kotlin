import Foundation

public enum LeanLubNullabilityPlanner {
    public static func shouldWrap(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        var flags: UInt64 = 0
        if anyMarked { flags += 1 }
        if anyCapable { flags += 2 }
        if baseCapable { flags += 4 }
        return requireLeanResult(LeanParser.lubNullabilityDecision(flags: flags)) == 1
    }
}
