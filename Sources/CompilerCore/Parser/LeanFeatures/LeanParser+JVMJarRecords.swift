import Foundation

package enum LeanJVMJarRecords {
    package static let localHeaderSize = 30
    package static let centralHeaderSize = 46
    package static let endRecordSize = 22
    // The word transport pads each pair of headers to a whole word.
    package static let entryStride = (localHeaderSize + centralHeaderSize + 7) / 8 * 8

    package struct Entry {
        let crc: UInt32
        let size: UInt32
        let nameLength: UInt16

        package init(crc: UInt32, size: UInt32, nameLength: UInt16) {
            self.crc = crc
            self.size = size
            self.nameLength = nameLength
        }
    }

    package static func encode(_ entries: [Entry]) -> Data? {
        var words: [UInt64] = []
        words.reserveCapacity(entries.count * 3)
        for entry in entries {
            words.append(UInt64(entry.crc))
            words.append(UInt64(entry.size))
            words.append(UInt64(entry.nameLength))
        }
        let entryWords = entryStride / MemoryLayout<UInt64>.size
        let endWords = (endRecordSize + 7) / 8
        let count = entries.count * entryWords + endWords
        let result = requireLeanResult(LeanParser.runScan(
            JVMJarRecordsInput(entries: words), capacityBoost: count - words.count
        ))
        guard result.fits else { return nil }
        precondition(result.packedRecords.count == count)
        return result.packedRecords.map(\.littleEndian).withUnsafeBytes { Data($0) }
    }
}
