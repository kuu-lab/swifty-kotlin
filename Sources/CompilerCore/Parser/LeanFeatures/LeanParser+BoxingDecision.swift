import Foundation

extension LeanParser {
    private typealias BoxingDecisionEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let boxingDecisionEntry = featureSymbol(
        "kswiftk_lean_parser_boxing_decision", as: BoxingDecisionEntry.self
    )

    /// Input: six classification words. Output: two verdict words (unbox, boxForCopy).
    static func boxingDecision(input: [UInt64]) -> (unbox: UInt64, boxForCopy: UInt64)? {
        guard let entry = boxingDecisionEntry else { return nil }
        var input = input
        var output = [UInt64](repeating: 0, count: 2)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, 2)
            }
        }
        guard written == 2 else { return nil }
        return (output[0], output[1])
    }
}
