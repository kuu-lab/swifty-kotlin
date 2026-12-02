import Foundation

public enum LeanMaxStackPlanner {
    public static func requirement(base: Int, widths: [Int]) -> Int {
        if let requirement = LeanParser.maxStackRequirement(base: base, widths: widths) {
            return requirement
        }
        return widths.reduce(base, +)
    }
}
