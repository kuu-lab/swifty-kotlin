@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibIrTableTests {

    private static func legacyReadInt32(_ bytes: [UInt8], at offset: Int) -> Result<Int32, KlibFormatError> {
        guard offset >= 0, bytes.count >= 4, offset <= bytes.count - 4 else {
            return .failure(.corruptChunk("truncated Int32 at offset \(offset)"))
        }
        return .success(Int32(bitPattern: UInt32(bytes[offset]) << 24
            | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3])))
    }

    @Test
    func readInt32MatchesLegacyKnownVectors() throws {
        let vectors: [([UInt8], Int32)] = [
            ([0x00, 0x00, 0x00, 0x00], 0),
            ([0x01, 0x23, 0x45, 0x67], 0x0123_4567),
            ([0xFE, 0xDC, 0xBA, 0x99], -0x0123_4567),
            ([0xFF, 0xFF, 0xFF, 0xFF], -1),
            ([0x7F, 0xFF, 0xFF, 0xFF], .max),
            ([0x80, 0x00, 0x00, 0x00], .min),
        ]
        for (word, value) in vectors {
            for (bytes, offset) in [(word, 0), ([0xAB] + word, 1), ([0xAB] + word + [0xCD], 1)] {
                let legacy = Self.legacyReadInt32(bytes, at: offset)
                #expect(legacy == .success(value))
                try checkInt32(bytes, at: offset, against: legacy)
            }
        }
    }

    @Test
    func readInt32MatchesLegacyTruncationAndOffsets() throws {
        let bytes: [UInt8] = [0x01, 0x23, 0x45, 0x67]
        for available in 0 ..< bytes.count {
            let prefix = Array(bytes.prefix(available))
            try checkInt32(prefix, at: 0, against: Self.legacyReadInt32(prefix, at: 0))
        }
        for offset in [Int.min, -1, 1, 2, 3, 4, 5, Int.max] {
            try checkInt32(bytes, at: offset, against: Self.legacyReadInt32(bytes, at: offset))
        }
    }

    private func checkInt32(_ bytes: [UInt8], at offset: Int, against legacy: Result<Int32, KlibFormatError>) throws {
        switch legacy {
        case let .success(value):
            #expect(try KlibChunkIO.readInt32(bytes, at: offset) == value)
        case let .failure(error):
            #expect(throws: error) { _ = try KlibChunkIO.readInt32(bytes, at: offset) }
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
