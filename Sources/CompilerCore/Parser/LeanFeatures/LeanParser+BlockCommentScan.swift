import Foundation

struct BlockCommentScanOutcome {
    let terminated: Bool
    let consumed: Int
}

extension LeanParser {
    private static let blockCommentScanEntry = featureSymbol("kswiftk_lean_parser_block_comment_scan", as: BlockCommentScanPlan.self)

    private typealias BlockCommentScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean nested block comment scan.
    /// Input words: `[count, byte...]` — the bytes after the opening `/*`.
    static func blockCommentScan(_ input: [UInt64]) -> BlockCommentScanOutcome? {
        guard let blockCommentScanCall = blockCommentScanEntry, !input.isEmpty else { return nil }
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                blockCommentScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 2 else { return nil }
        return BlockCommentScanOutcome(terminated: output[0] == 1, consumed: Int(output[1]))
    }
}
