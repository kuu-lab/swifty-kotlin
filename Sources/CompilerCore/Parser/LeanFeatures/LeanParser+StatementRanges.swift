import Foundation

extension LeanParser {
    static func statementRangesScan(_ input: [UInt64]) -> [(Int, Int)]? {
        guard input.count >= 1 else { return nil }
        let tokens = Array(input.dropFirst())
        guard let result = runScan(
            StatementRangesInput(tokens: tokens),
            capacityBoost: 2 * (tokens.count + 1)
        ) else { return nil }
        let flat = result.ranges
        guard flat.count % 2 == 0 else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(flat.count / 2)
        for i in 0 ..< flat.count / 2 {
            ranges.append((Int(flat[2 * i]), Int(flat[2 * i + 1])))
        }
        return ranges
    }
}
