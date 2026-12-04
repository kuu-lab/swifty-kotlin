import Foundation

extension LeanParser {
    enum KlibIrIndexResult {
        case offsets([Int])
        case invalidSize(Int)
        case incompleteSizeHeader
        case truncatedPayload
    }

    static func klibIrIndexOffsets(sizes: [Int], chunkSize: Int, headerSize: Int?) -> KlibIrIndexResult? {
        var words = [UInt64(chunkSize), headerSize.map(UInt64.init) ?? .max]
        words.reserveCapacity(sizes.count + 2)
        for size in sizes { words.append(UInt64(bitPattern: Int64(size))) }
        guard let result = runScan(KlibIrIndexInput(words: words)),
              let status = result.output.first else { return nil }
        switch (status, result.output.count) {
        case (0, _): return .offsets(result.output.dropFirst().map(Int.init))
        case (1, 2): return .invalidSize(Int(Int64(bitPattern: result.output[1])))
        case (2, 1): return .incompleteSizeHeader
        case (3, 1): return .truncatedPayload
        default: return nil
        }
    }
}
