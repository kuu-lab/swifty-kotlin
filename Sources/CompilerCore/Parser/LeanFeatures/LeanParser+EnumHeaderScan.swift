import Foundation

struct EnumHeaderScanOutcome {
    let bodyFound: Bool
    let index: Int
}

extension LeanParser {
    /// Runs the Lean enum header scan over encoded token words.
    static func enumHeaderScan(_ input: [UInt64]) -> EnumHeaderScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(EnumHeaderScanInput(words: Array(input.dropFirst()))) else { return nil }
        return EnumHeaderScanOutcome(bodyFound: result.bodyFound != 0, index: Int(result.index))
    }
}
