import Foundation

extension LeanParser {
    struct CompactMetadataIndexScan: Equatable {
        let recordCount: Int
        let stringCount: Int
        let tableStart: Int
        let bodyStart: Int
        let stringRanges: [Range<Int>]
    }

    private static let compactMetadataIndexEntry = featureSymbol(
        "kswiftk_lean_parser_compact_metadata_index", as: WordPlan.self
    )

    /// Scans the compact v3 metadata header and length-prefixed string table
    /// with the bundled Lean implementation.
    static func scanCompactMetadataIndex(_ bytes: UnsafeBufferPointer<UInt8>) -> CompactMetadataIndexScan? {
        guard let plan = compactMetadataIndexEntry else { return nil }
        let input = bytes.map(UInt64.init)
        var inputStorage = input.isEmpty ? [0] : input
        let maximumStringCount = max(1, bytes.count / 4)
        var output = [UInt64](repeating: 0, count: 5 + maximumStringCount * 2)
        let written = inputStorage.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written <= UInt64(output.count) else { return nil }
        let writtenCount = Int(written)
        guard writtenCount >= 5, output[0] == 0 else { return nil }

        func integer(_ word: UInt64) -> Int? {
            word <= UInt64(Int.max) ? Int(word) : nil
        }
        guard let recordCount = integer(output[1]),
              let stringCount = integer(output[2]),
              let tableStart = integer(output[3]),
              let bodyStart = integer(output[4]),
              tableStart <= bodyStart, bodyStart <= bytes.count,
              writtenCount == 5 + stringCount * 2
        else { return nil }

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(stringCount)
        for index in 0 ..< stringCount {
            let offset = 5 + index * 2
            guard let start = integer(output[offset]),
                  let finish = integer(output[offset + 1]),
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
