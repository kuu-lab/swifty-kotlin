import Foundation

extension LeanParser {
    private typealias SuppressionRangeEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let suppressionRangeEntry = featureSymbol(
        "kswiftk_lean_parser_suppression_range", as: SuppressionRangeEntry.self
    )

    /// Input: count, query file/start/end/severity, then per-entry file/start/end/constraint.
    /// Output: single verdict word.
    static func suppressionRange(input: [UInt64]) -> UInt64? {
        guard let entry = suppressionRangeEntry else { return nil }
        var input = input
        var output = [UInt64](repeating: 0, count: 1)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, 1)
            }
        }
        guard written == 1 else { return nil }
        return output[0]
    }
}
