import Foundation

extension LeanParser {
    struct CompactMetadataIndexScan: Equatable {
        let recordCount: Int
        let stringCount: Int
        let tableStart: Int
        let bodyStart: Int
        let stringRanges: [Range<Int>]
    }

    /// Scans the compact v3 metadata header and length-prefixed string table
    /// with the bundled Lean implementation.
    static func scanCompactMetadataIndex(_ bytes: UnsafeBufferPointer<UInt8>) -> CompactMetadataIndexScan? {
        let input = bytes.map(UInt64.init)
        let maximumStringCount = max(1, bytes.count / 4)
        guard let result = runScan(
            CompactMetadataIndexInput(words: input),
            capacityBoost: maximumStringCount * 2 + 8
        ), result.valid != 0 else { return nil }

        func integer(_ word: UInt64) -> Int? {
            word <= UInt64(Int.max) ? Int(word) : nil
        }
        guard let recordCount = integer(result.recordCount),
              let stringCount = integer(result.stringCount),
              let tableStart = integer(result.tableStart),
              let bodyStart = integer(result.bodyStart),
              tableStart <= bodyStart, bodyStart <= bytes.count,
              result.stringRanges.count == stringCount * 2
        else { return nil }

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(stringCount)
        for index in 0 ..< stringCount {
            let offset = index * 2
            guard let start = integer(result.stringRanges[offset]),
                  let finish = integer(result.stringRanges[offset + 1]),
                  start <= finish, finish <= tableStart
            else { return nil }
            ranges.append(start ..< finish)
        }
        return CompactMetadataIndexScan(
            recordCount: recordCount,
            stringCount: stringCount,
            tableStart: tableStart,
            bodyStart: bodyStart,
            stringRanges: ranges
        )
    }
}
