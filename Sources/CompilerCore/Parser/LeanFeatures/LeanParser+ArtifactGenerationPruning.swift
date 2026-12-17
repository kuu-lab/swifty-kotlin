import Foundation

extension LeanParser {
    static func artifactGenerationDeletionIndices(
        modificationTimes: [Date],
        currentIndex: Int?,
        maxGenerations: Int,
        minimumAge: TimeInterval,
        now: Date
    ) -> [Int]? {
        let input = ArtifactGenerationPruningInput(
            modificationTimeBits: modificationTimes.map { $0.timeIntervalSinceReferenceDate.bitPattern },
            currentIndex: UInt64(currentIndex ?? modificationTimes.count),
            maxGenerations: UInt64(maxGenerations),
            nowBits: now.timeIntervalSinceReferenceDate.bitPattern,
            minimumAgeBits: minimumAge.bitPattern
        )
        guard let result = runScan(input),
              result.indices.allSatisfy({ $0 < UInt64(modificationTimes.count) })
        else {
            return nil
        }
        return result.indices.map(Int.init)
    }
}
