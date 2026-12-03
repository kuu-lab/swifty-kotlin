import Foundation

extension LeanParser {
    private static let statementRangesEntry = featureSymbol("kswiftk_lean_parser_statement_ranges", as: StatementRangesPlan.self)

    private typealias StatementRangesPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean statement range scan.
    /// Input: `[count, tokenWords...]`; returns (start, endExclusive) pairs.
    static func statementRangesScan(_ input: [UInt64]) -> [(Int, Int)]? {
        guard let call = statementRangesEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1 + 2 * (input.count + 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        let rangeCount = Int(output[0])
        guard count == 1 + 2 * rangeCount else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for i in 0 ..< rangeCount {
            ranges.append((Int(output[1 + 2 * i]), Int(output[2 + 2 * i])))
        }
        return ranges
    }
}
