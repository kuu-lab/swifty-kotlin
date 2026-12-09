import Foundation

extension LeanParser {
    static func objectLiteralMemberRanges(_ input: [UInt64], maximumRanges: Int) -> [(Int, Int)]? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(
            ObjectLiteralMemberRangesInput(words: input),
            capacityBoost: 1 + maximumRanges * 2 + 4
        ), result.valid != 0 else { return nil }
        let output = result.output
        let writtenCount = output.count
        guard writtenCount >= 1, writtenCount <= 1 + maximumRanges * 2 else { return nil }
        let rangeCount = Int(output[0])
        guard writtenCount == 1 + rangeCount * 2 else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for index in 0..<rangeCount {
            ranges.append((Int(output[1 + index * 2]), Int(output[2 + index * 2])))
        }
        return ranges
    }
}
