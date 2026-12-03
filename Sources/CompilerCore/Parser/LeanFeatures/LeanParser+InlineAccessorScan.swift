import Foundation

extension LeanParser {
    private static let inlineAccessorScanEntry = featureSymbol("kswiftk_lean_parser_inline_accessor_scan", as: InlineAccessorScanPlan.self)

    private typealias InlineAccessorScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean inline accessor scan.
    /// Input words: `[count, sibling, tokenClass...]`; returns the 1-based
    /// accessor index or 0 when none exists.
    static func inlineAccessorScan(_ input: [UInt64]) -> Int? {
        guard let call = inlineAccessorScanEntry, input.count >= 2 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return Int(output[0])
    }
}
