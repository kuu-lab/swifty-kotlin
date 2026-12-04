import Foundation

extension LeanParser {
    /// Runs the Lean object-literal accessor scan.
    /// Input: `[count, startIdx, allowIncomplete, tokenWords...]`;
    /// returns the 1-based accessor index or 0.
    static func objectAccessorScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 3 else { return nil }
        guard let result = runScan(ObjectAccessorScanInput(
            tokens: Array(input.dropFirst(3)),
            startIndex: input[1],
            allowIncomplete: input[2] == 0 ? 0 : 1
        )) else { return nil }
        return Int(result.position)
    }
}
