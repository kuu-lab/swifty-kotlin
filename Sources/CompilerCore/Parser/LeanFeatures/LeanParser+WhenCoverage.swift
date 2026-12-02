import Foundation

extension LeanParser {
    private static let whenCoverageEntry = featureSymbol("kswiftk_lean_parser_when_coverage", as: WhenCoverage.self)

    private typealias WhenCoverage = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafePointer<UInt64>?, Int, UInt8
    ) -> Int32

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
        guard let whenCoverage = whenCoverageEntry else { return nil }
        let candidates = sortedUnique(candidates)
        let covered = sortedUnique(covered)
        let result = candidates.withUnsafeBufferPointer { candidateBuffer in
            covered.withUnsafeBufferPointer { coveredBuffer in
                whenCoverage(
                    candidateBuffer.baseAddress, candidateBuffer.count,
                    coveredBuffer.baseAddress, coveredBuffer.count,
                    hasElse ? 1 : 0
                )
            }
        }
        return result < 0 ? nil : result == 1
    }
}
