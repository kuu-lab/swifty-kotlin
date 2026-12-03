import Foundation

extension LeanParser {
    private static let inlineBodyScanEntry = featureSymbol("kswiftk_lean_parser_inline_body_scan", as: InlineBodyScanPlan.self)

    private typealias InlineBodyScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean inline control-flow body scan.
    /// Input words: `[count, flags, word...]`; returns the consumed count.
    static func inlineBodyScan(_ input: [UInt64]) -> UInt64? {
        guard let inlineBodyScanCall = inlineBodyScanEntry, input.count >= 2 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                inlineBodyScanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] != UInt64.max else { return nil }
        return output[0]
    }
}
