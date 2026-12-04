import Foundation

extension LeanParser {
    /// Runs the Lean inline control-flow body scan.
    /// Input words: `[count, flags, word...]`; returns the consumed count.
    static func inlineBodyScan(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        return runScan(InlineBodyScanInput(
            words: Array(input.dropFirst(2)),
            flags: input[1]
        ))?.consumed
    }
}
