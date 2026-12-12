@testable import CompilerCore
import Testing

@Suite
struct KlibIrIndexLeanParityTests {
    @Test
    func nestedLookupRespectsTheOwningRowAndEmptyRanges() throws {
        let firstRow = encode([[], [0x42], []], usesVarint: true)
        let lastRow = encode([[0x81]], usesVarint: false)
        let bytes = encode([firstRow, lastRow], usesVarint: true)

        let table = try KlibIrMultiTable(bytes: bytes)
        #expect(try table.columnCount(row: 0) == 3)
        #expect(try table.element(row: 0, column: 0).isEmpty)
        #expect(Array(try table.element(row: 0, column: 1)) == [0x42])
        #expect(try table.element(row: 0, column: 2).endIndex == bytes.count - lastRow.count)
        #expect(try table.element(row: 1, column: 0).endIndex == bytes.count)

        let truncated = encode([word(-1) + [0x80], lastRow], usesVarint: false)
        let truncatedTable = try KlibIrMultiTable(bytes: truncated)
        // The outer count and two row lengths precede the first row's count.
        let truncatedOffset = 4 * MemoryLayout<Int32>.size
        #expect(throws: KlibFormatError.corruptChunk("truncated uvarint at offset \(truncatedOffset)")) {
            _ = try truncatedTable.element(row: 0, column: 0)
        }
        #expect(Array(try truncatedTable.element(row: 1, column: 0)) == [0x81])
    }

    private func word(_ value: Int32) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian) { Array($0) }
    }

    private func encode(_ elements: [[UInt8]], usesVarint: Bool) -> [UInt8] {
        let count = Int32(elements.count)
        var bytes = word(usesVarint ? -count : count)
        for element in elements {
            if usesVarint {
                var size = element.count
                while size >= 128 {
                    bytes.append(UInt8(size & 0x7F) | 0x80)
                    size >>= 7
                }
                bytes.append(UInt8(size))
            } else {
                bytes += word(Int32(element.count))
            }
        }
        for element in elements { bytes += element }
        return bytes
    }
}
