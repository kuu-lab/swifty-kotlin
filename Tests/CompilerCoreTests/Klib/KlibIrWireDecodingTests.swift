@testable import CompilerCore
import Testing
import Foundation

@Suite
struct KlibIrIndexTests {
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

@Suite
struct KlibIrTableTests {

    private static func declarationWords(_ words: [Int32]) -> [UInt8] {
        var bytes: [UInt8] = []
        for word in words { appendInt32(&bytes, word) }
        return bytes
    }

    @Test
    func declarationRowHonorsSignedCountsAndSliceBounds() throws {
        let empty = Self.declarationWords([0])
        #expect(try KlibIrDeclarationTable(bytes: empty).count == 0)
        for (start, end) in [(-1, 4), (0, 5), (1, 4), (4, 3), (0, -1), (Int.max, Int.max)] {
            #expect(throws: KlibFormatError.corruptChunk("truncated declaration header")) {
                _ = try KlibIrDeclarationTable(bytes: empty, at: start, end: end)
            }
        }
        for count in [Int32.min, -1, 1, Int32.max] {
            #expect(throws: KlibFormatError.corruptChunk("invalid declaration count \(count)")) {
                _ = try KlibIrDeclarationTable(bytes: Self.declarationWords([count]))
            }
        }
    }

    @Test
    func declarationCoordinatesRespectHeaderAndEndExclusiveLimit() throws {
        for (offset, size): (Int32, Int32) in [(-1, 0), (15, 0), (17, 0), (16, -1), (16, 1), (16, .max)] {
            let bytes = Self.declarationWords([1, -7, offset, size]) + [0xAA]
            #expect(throws: KlibFormatError.corruptChunk("declaration -7 coordinates out of bounds")) {
                _ = try KlibIrDeclarationTable(bytes: bytes, end: 16)
            }
        }
        let bytes = Self.declarationWords([1, .min, 16, 0])
        let table = try KlibIrDeclarationTable(bytes: bytes)
        #expect(try table.element(.min).isEmpty)
    }

    @Test
    func declarationCoordinatesAreCheckedBeforeDuplicateIds() {
        let prefix = Self.declarationWords([2, -2, 28, 0, -2])
        #expect(throws: KlibFormatError.corruptChunk("duplicate declaration id -2")) {
            _ = try KlibIrDeclarationTable(bytes: prefix + Self.declarationWords([28, 0]))
        }
        #expect(throws: KlibFormatError.corruptChunk("declaration -2 coordinates out of bounds")) {
            _ = try KlibIrDeclarationTable(bytes: prefix + Self.declarationWords([27, 0]))
        }
    }

    @Test
    func declarationScanReturnsAllTriplesBeyondBridgeSlack() throws {
        let count: Int32 = 128
        var words = [count]
        for id in 0 ..< count { words += [id, 4 + 12 * count, 1] }
        let table = try KlibIrDeclarationTable(bytes: Self.declarationWords(words) + [0xAA])
        #expect(table.count == Int(count))
        #expect(Array(try table.element(count - 1)) == [0xAA])
    }

    @Test
    func readInt32RejectsOutOfRangeOffsets() {
        let bytes: [UInt8] = [0x01, 0x23, 0x45, 0x67]
        for offset in [-1, Int.max] {
            #expect(throws: KlibFormatError.corruptChunk("truncated Int32 at offset \(offset)")) {
                _ = try KlibChunkIO.readInt32(bytes, at: offset)
            }
        }
    }

    @Test
    func readsBigEndianDeclarationHeadersAtNonzeroOffset() throws {
        let bytes: [UInt8] = [
            0xCD,
            0, 0, 0, 1,
            0xFE, 0xDC, 0xBA, 0x99,
            0, 0, 0, 16,
            0, 0, 0, 2,
            0xAB, 0xCD,
        ]
        let table = try KlibIrDeclarationTable(bytes: bytes, at: 1)
        #expect(table.count == 1)
        #expect(Array(try table.element(-0x0123_4567)) == [0xAB, 0xCD])
    }

    /// `count` + `count` Int32 sizes + payloads (Kotlin pre-2.4 layout).
    private static func fixedTable(_ elements: [[UInt8]]) -> [UInt8] {
        var bytes: [UInt8] = []
        appendInt32(&bytes, Int32(elements.count))
        for element in elements { appendInt32(&bytes, Int32(element.count)) }
        for element in elements { bytes += element }
        return bytes
    }

    /// Negative count + unsigned-LEB128 sizes (Kotlin 2.4 layout).
    private static func varintTable(_ elements: [[UInt8]]) -> [UInt8] {
        var bytes: [UInt8] = []
        appendInt32(&bytes, Int32(-elements.count))
        for element in elements { appendUVarint(&bytes, UInt32(element.count)) }
        for element in elements { bytes += element }
        return bytes
    }

    private static func appendInt32(_ bytes: inout [UInt8], _ value: Int32) {
        let big = UInt32(bitPattern: value).bigEndian
        withUnsafeBytes(of: big) { bytes += $0 }
    }

    private static func appendUVarint(_ bytes: inout [UInt8], _ value: UInt32) {
        var value = value
        while true {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
            if value == 0 { break }
        }
    }

    // MARK: - Single table

    @Test
    func readsFixedSizeElements() throws {
        let table = try KlibIrTable(bytes: Self.fixedTable([[1, 2, 3], [9], []]))
        #expect(table.count == 3)
        #expect(Array(try table.element(0)) == [1, 2, 3])
        #expect(Array(try table.element(1)) == [9])
        #expect(Array(try table.element(2)) == [])
    }

    @Test
    func readsVarintSizeElements() throws {
        let elements: [[UInt8]] = [[1, 2, 3], [UInt8](repeating: 7, count: 300)]
        let table = try KlibIrTable(bytes: Self.varintTable(elements))
        #expect(table.count == 2)
        #expect(Array(try table.element(0)) == [1, 2, 3])
        #expect(Array(try table.element(1)) == elements[1])
    }

    @Test
    func rejectsElementIndexOutOfBounds() throws {
        let table = try KlibIrTable(bytes: Self.fixedTable([[1]]))
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(1)
        }
    }

    @Test
    func rejectsTruncatedPayload() {
        var bytes = Self.fixedTable([[1, 2, 3]])
        bytes.removeLast()
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrTable(bytes: bytes)
        }
    }

    // MARK: - Multi table

    @Test
    func readsMultiTableCells() throws {
        // Two rows; row contents are inner tables.
        let row0 = Self.fixedTable([[10, 11], [12]])
        let row1 = Self.fixedTable([[20]])
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([row0, row1]))
        #expect(table.rowCount == 2)
        #expect(try table.columnCount(row: 0) == 2)
        #expect(try table.columnCount(row: 1) == 1)
        #expect(Array(try table.element(row: 0, column: 0)) == [10, 11])
        #expect(Array(try table.element(row: 0, column: 1)) == [12])
        #expect(Array(try table.element(row: 1, column: 0)) == [20])
    }

    @Test
    func rejectsMultiTableIndexOutOfBounds() throws {
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([Self.fixedTable([[1]])]))
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(row: 0, column: 1)
        }
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(row: 5, column: 0)
        }
    }

    // MARK: - Declaration coordinate tables

    @Test
    func readsDeclarationTable() throws {
        // count=2; (declId, offset, size) triples; offsets relative to
        // table start.
        var bytes: [UInt8] = []
        Self.appendInt32(&bytes, 2)
        let headerSize = 4 + 2 * 12
        Self.appendInt32(&bytes, 7); Self.appendInt32(&bytes, Int32(headerSize)); Self.appendInt32(&bytes, 3)
        Self.appendInt32(&bytes, 42); Self.appendInt32(&bytes, Int32(headerSize + 3)); Self.appendInt32(&bytes, 2)
        bytes += [1, 2, 3]
        bytes += [4, 5]

        let table = try KlibIrDeclarationTable(bytes: bytes)
        #expect(table.count == 2)
        #expect(Array(try table.element(7)) == [1, 2, 3])
        #expect(Array(try table.element(42)) == [4, 5])
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(99)
        }
    }

    @Test
    func readsDeclarationMultiTable() throws {
        // Two file rows; each row is a declaration coordinate table.
        func row(declId: Int32, payload: [UInt8]) -> [UInt8] {
            var row: [UInt8] = []
            Self.appendInt32(&row, 1)
            Self.appendInt32(&row, declId)
            Self.appendInt32(&row, 16) // offset just past the header
            Self.appendInt32(&row, Int32(payload.count))
            row += payload
            return row
        }
        let table = try KlibIrDeclarationMultiTable(
            bytes: Self.fixedTable([row(declId: 3, payload: [0xAA]), row(declId: 9, payload: [0xBB, 0xCC])])
        )
        #expect(table.fileCount == 2)
        #expect(try table.declarationIds(fileIndex: 0) == [3])
        #expect(try table.declarationIds(fileIndex: 1) == [9])
        #expect(Array(try table.element(fileIndex: 0, declarationId: 3)) == [0xAA])
        #expect(Array(try table.element(fileIndex: 1, declarationId: 9)) == [0xBB, 0xCC])
    }

    @Test
    func rejectsInvalidCountsAndNegativeSizesBeforeAllocation() {
        let invalidHeaders: [[Int32]] = [[1, -1], [Int32.max], [Int32.min], [-5, 0]]
        for words in invalidHeaders {
            var bytes: [UInt8] = []
            for word in words { Self.appendInt32(&bytes, word) }
            #expect(throws: KlibFormatError.self) { _ = try KlibIrTable(bytes: bytes) }
        }
    }

    @Test
    func rejectsVarintOverflow() {
        #expect(throws: KlibFormatError.self) {
            _ = try KlibChunkIO.readUVarint([0xFF, 0xFF, 0xFF, 0xFF, 0x10], at: 0)
        }
        #expect(throws: KlibFormatError.self) {
            _ = try KlibChunkIO.readUVarint([1], at: -1)
        }
    }

    @Test
    func rejectsInnerPayloadCrossingIntoNextRow() throws {
        var invalidRow: [UInt8] = []
        Self.appendInt32(&invalidRow, 1)
        Self.appendInt32(&invalidRow, 5)
        invalidRow.append(0xAA) // Only one byte belongs to this row.
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([invalidRow, Self.fixedTable([[2]])]))
        #expect(throws: KlibFormatError.self) { _ = try table.element(row: 0, column: 0) }
    }

    @Test
    func rejectsDeclarationCoordinatesOutsideOwningRow() throws {
        var invalidRow: [UInt8] = []
        for word in [Int32(1), 7, 16, 5] { Self.appendInt32(&invalidRow, word) }
        invalidRow.append(0xAA)
        let table = try KlibIrDeclarationMultiTable(bytes: Self.fixedTable([invalidRow, [0, 0, 0, 0]]))
        #expect(throws: KlibFormatError.self) { _ = try table.element(fileIndex: 0, declarationId: 7) }
    }

    @Test
    func rejectsDeclarationPayloadOverlappingHeader() {
        var bytes: [UInt8] = []
        for word in [Int32(1), 7, 4, 1] { Self.appendInt32(&bytes, word) }
        #expect(throws: KlibFormatError.self) { _ = try KlibIrDeclarationTable(bytes: bytes) }
    }
}
