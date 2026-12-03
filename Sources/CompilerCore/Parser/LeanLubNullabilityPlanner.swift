import Foundation

public enum LeanLubNullabilityPlanner {
    public static func shouldWrap(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        return requireLeanResult(LeanParser.lubNullabilityDecision(
            anyMarked: anyMarked ? 1 : 0, anyCapable: anyCapable ? 1 : 0, baseCapable: baseCapable ? 1 : 0
        )) == 1
    }
}
