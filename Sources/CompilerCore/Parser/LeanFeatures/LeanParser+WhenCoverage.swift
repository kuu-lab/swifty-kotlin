import Foundation

extension LeanParser {
    private static func sortedUnique(_ values: [UInt64]) -> [UInt64] {
        let sorted = values.sorted()
        var unique: [UInt64] = []
        unique.reserveCapacity(sorted.count)
        for value in sorted where unique.last != value {
            unique.append(value)
        }
        return unique
    }

    static func whenCoverage(candidates: [UInt64], covered: [UInt64], hasElse: Bool) -> Bool? {
        let candidates = sortedUnique(candidates)
        let covered = sortedUnique(covered)
        var stream: [UInt64] = [UInt64(candidates.count)]
        stream.append(contentsOf: candidates)
        stream.append(UInt64(covered.count))
        stream.append(contentsOf: covered)
        guard let result = runScan(WhenCoverageInput(words: stream, hasElse: hasElse ? 1 : 0)) else { return nil }
        return result.exhaustive == 1
    }
}
