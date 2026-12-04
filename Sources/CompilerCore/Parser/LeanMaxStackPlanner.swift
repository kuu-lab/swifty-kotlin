import Foundation

public enum LeanMaxStackPlanner {
    public static func requirement(base: Int, widths: [Int]) -> Int {
        let words = [UInt64(base), UInt64(widths.count)] + widths.map { UInt64($0) }
        guard let result = LeanParser.runScan(MaxStackBoundInput(words: words)), result.valid != 0 else {
            preconditionFailure("LeanMaxStackPlanner did not return a valid result")
        }
        return Int(result.requirement)
    }
}
