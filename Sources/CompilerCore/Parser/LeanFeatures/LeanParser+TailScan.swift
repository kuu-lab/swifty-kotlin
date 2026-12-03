import Foundation

extension LeanParser {
    private static let tailScanEntry = featureSymbol("kswiftk_lean_parser_tail_scan", as: TailScanPlan.self)

    private typealias TailScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean declaration/statement tail-scan decision.
    /// Input words: `[mode, tokenBits, nextTokenBits, stateBits, oracleBits]`;
    /// returns the encoded PTSAction.
    static func tailScanDecision(_ input: [UInt64]) -> UInt64? {
        guard let tailScanCall = tailScanEntry, input.count >= 5 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                tailScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] != UInt64.max, output[0] <= 11 else { return nil }
        return output[0]
    }
}
