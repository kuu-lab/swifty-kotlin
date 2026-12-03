import Foundation

extension LeanParser {
    /// Runs the Lean do-while condition keyword scan.
    /// Input words: `[count, startIndex, cls...]`; returns the scan result
    /// word — `0` for not-found, or `index + 1` for the matched `while`.
    static func doWhileScan(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        return runScan(DoWhileScanInput(
            tokens: Array(input.dropFirst(2)),
            startIndex: input[1]
        ))?.encoded
    }
}
