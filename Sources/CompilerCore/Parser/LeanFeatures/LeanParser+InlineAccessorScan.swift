import Foundation

extension LeanParser {
    /// Runs the Lean inline accessor scan.
    /// Input words: `[count, sibling, tokenClass...]`; returns the 1-based
    /// accessor index or 0 when none exists.
    static func inlineAccessorScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(InlineAccessorScanInput(
            tokens: Array(input.dropFirst(2)),
            sibling: input[1] == 0 ? 0 : 1
        )) else { return nil }
        return Int(result.position)
    }
}
