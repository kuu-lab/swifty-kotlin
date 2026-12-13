#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension CompactMetadataIndexTests {
    @Test func leanScanHandlesLargeStringTables() throws {
        let stringCount = 25_000
        let stringBytes = 4 * stringCount
        var data = CompactMetadataIndex.magic
        for value in [0, stringCount, stringBytes, CompactMetadataIndex.entrySize] {
            CompactMetadataIndex.append(UInt32(value), to: &data)
        }
        let stringsStart = data.count
        data.append(Data(repeating: 0, count: stringBytes))

        let result = data.withUnsafeBytes { raw in
            LeanParser.scanCompactMetadataIndex(raw.bindMemory(to: UInt8.self))
        }
        let scan = try #require(result)
        #expect(scan.stringCount == stringCount)
        #expect(scan.tableStart == data.count)
        #expect(scan.bodyStart == data.count)
        let emptyStringRanges = (1 ... stringCount).map { index in
            let offset = stringsStart + 4 * index
            return offset ..< offset
        }
        #expect(scan.stringRanges == emptyStringRanges)
    }
}
#endif
