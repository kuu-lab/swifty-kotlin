import Foundation

public enum LeanMaxStackPlanner {
    public static func requirement(base: Int, widths: [Int]) -> Int {
        requireLeanResult(LeanParser.maxStackRequirement(base: base, widths: widths))
    }
}
