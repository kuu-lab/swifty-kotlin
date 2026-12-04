import Foundation

extension LeanParser {
    /// Runs the Lean lambda body range scan through the generated typed binding.
    /// Input: `[count, tokenWords...]`; returns (start, endExclusive) pairs.
    static func lambdaBodyRangesScan(_ input: [UInt64]) -> [(Int, Int)]? {
        guard input.count >= 1, Int(input[0]) == input.count - 1 else { return nil }
        guard let result = runScan(LambdaBodyRangesInput(words: Array(input.dropFirst()))) else {
            return nil
        }
        let words = result.output
        guard let rawCount = words.first, rawCount <= UInt64(Int.max) else { return nil }
        let rangeCount = Int(rawCount)
        guard rangeCount >= 0, words.count == 1 + 2 * rangeCount else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for i in 0 ..< rangeCount {
            ranges.append((Int(words[1 + 2 * i]), Int(words[2 + 2 * i])))
        }
        return ranges
    }
}
