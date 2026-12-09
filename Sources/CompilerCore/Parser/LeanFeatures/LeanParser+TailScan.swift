import Foundation

extension LeanParser {
    static func tailScanDecision(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 5 else { return nil }
        guard let result = runWordBatch([TailScanInput(
            mode: input[0],
            tokenBits: input[1],
            nextTokenBits: input[2],
            stateBits: input[3],
            oracleBits: input[4]
        )])?.first else { return nil }
        guard result.encoded <= 11 else { return nil }
        return result.encoded
    }
}
