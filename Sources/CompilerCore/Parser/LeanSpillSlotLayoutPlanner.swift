import Foundation

public enum LeanSpillSlotLayoutPlanner {
    /// Assign sequential slot indices to the ordered spilled expressions.
    public static func slots(count: Int) -> [Int64]? {
        guard count >= 0 else { return nil }
        let ids = (0..<count).map { UInt64($0 + 1) }
        let words = [UInt64(count)] + ids
        guard let result = LeanParser.runScan(SpillSlotLayoutInput(words: words)),
              result.valid != 0, result.slots.count == count else {
            return nil
        }
        return result.slots.map { Int64(bitPattern: $0) }
    }

    public static func fallback(count: Int) -> [Int64] {
        (0..<count).map { Int64($0) }
    }
}
