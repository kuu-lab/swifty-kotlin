import Foundation

struct BlockCommentScanOutcome {
    let terminated: Bool
    let consumed: Int
}

extension LeanParser {
    static func blockCommentScan(_ input: [UInt64]) -> BlockCommentScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(BlockCommentScanInput(
            bytes: input.dropFirst().map { UInt8(truncatingIfNeeded: $0) }
        )) else { return nil }
        return BlockCommentScanOutcome(terminated: result.terminated, consumed: Int(result.consumed))
    }
}
