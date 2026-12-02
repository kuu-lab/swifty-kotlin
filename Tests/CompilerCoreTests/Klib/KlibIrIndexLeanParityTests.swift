@testable import CompilerCore
import Testing

@Suite
struct KlibIrIndexLeanParityTests {
    @Test(arguments: [false, true])
    func matchesSwiftAtEveryTruncation(usesVarint: Bool) throws {
        let cases: [[[UInt8]]] = [[[]], [[], [1], [], Array(repeating: 2, count: 130), []]]
        for elements in cases {
            let table = encode(elements, usesVarint: usesVarint)
            let prefix: [UInt8] = [0xAA, 0xBB, 0xCC]
            let bytes = prefix + table + [0xDD, 0xEE]
            for end in prefix.count ... prefix.count + table.count {
                try expectParity(bytes, at: prefix.count, end: end)
            }
            try expectParity(bytes, at: prefix.count, end: nil)
        }
    }

    @Test
    func matchesSwiftForMalformedHeadersAndBounds() throws {
        let cases: [[UInt8]] = [
            word(0),
            word(.max),
            word(.min),
            word(1) + word(-1),
            word(2) + word(8) + word(6),
            word(-2) + [0, 0x80],
            word(-2) + [127, 0x80],
            word(-1) + [0x80, 0x80, 0x80, 0x80, 0x10],
            word(-1) + [0xFF, 0xFF, 0xFF, 0xFF, 0x0F],
            word(-1) + [0x80, 0x00],
        ]
        for bytes in cases {
            try expectParity(bytes, at: 0, end: nil)
        }
        for (start, end) in [(-1, 4), (0, -1), (0, 5), (1, 4), (.max, 4)] {
            try expectParity(word(0), at: start, end: end)
        }
    }

    @Test
    func nestedLookupRespectsTheOwningRowAndEmptyRanges() throws {
        let firstRow = encode([[], [0x42], []], usesVarint: true)
        let lastRow = encode([[0x81]], usesVarint: false)
        let bytes = encode([firstRow, lastRow], usesVarint: true)
        try expectParity(bytes, at: 0, end: nil)
        let rows = try legacyOffsets(bytes, at: 0, end: nil)
        try expectParity(bytes, at: rows[0], end: rows[1])
        try expectParity(bytes, at: rows[1], end: rows[2])

        let table = try KlibIrMultiTable(bytes: bytes)
        #expect(try table.columnCount(row: 0) == 3)
        #expect(try table.element(row: 0, column: 0).isEmpty)
        #expect(Array(try table.element(row: 0, column: 1)) == [0x42])
        #expect(try table.element(row: 0, column: 2).endIndex == rows[1])
        #expect(try table.element(row: 1, column: 0).endIndex == bytes.count)

        let truncated = encode([word(-1) + [0x80], lastRow], usesVarint: false)
        let truncatedRows = try legacyOffsets(truncated, at: 0, end: nil)
        try expectParity(truncated, at: truncatedRows[0], end: truncatedRows[1])
        let truncatedTable = try KlibIrMultiTable(bytes: truncated)
        #expect(throws: KlibFormatError.corruptChunk("truncated uvarint at offset \(truncatedRows[0] + 4)")) {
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

    private func outcome(_ parse: () throws -> [Int]) throws -> Result<[Int], KlibFormatError> {
        do {
            return .success(try parse())
        } catch let error as KlibFormatError {
            return .failure(error)
        }
    }

    private func expectParity(_ bytes: [UInt8], at start: Int, end: Int?) throws {
        let expected = try outcome { try legacyOffsets(bytes, at: start, end: end) }
        let actual = try outcome { try KlibChunkIO.parseIndexToOffsets(in: bytes, at: start, end: end) }
        #expect(actual == expected, "bytes: \(bytes.count), start: \(start), end: \(String(describing: end))")
    }

    // The previous Swift calculation, kept independent of the Lean result.
    private func legacyOffsets(_ bytes: [UInt8], at start: Int, end: Int?) throws -> [Int] {
        let limit = end ?? bytes.count
        guard start >= 0, limit <= bytes.count, limit >= 4, start <= limit - 4 else {
            throw KlibFormatError.corruptChunk("truncated table header at offset \(start)")
        }
        let signedCount = try Int(KlibChunkIO.readInt32(bytes, at: start))
        let count = abs(signedCount)
        let usesVarint = signedCount < 0
        var position = start + 4
        guard count <= (limit - position) / (usesVarint ? 1 : 4) else {
            throw KlibFormatError.corruptChunk("element count exceeds table header size")
        }
        var offsets = [0]
        for i in 0 ..< count {
            let size: Int
            if usesVarint {
                let (value, next) = try KlibChunkIO.readUVarint(bytes, at: position, end: limit)
                size = Int(value)
                position = next
            } else {
                size = try Int(KlibChunkIO.readInt32(bytes, at: position))
                position += 4
            }
            guard size >= 0, size <= limit - start - offsets[i] else {
                throw KlibFormatError.corruptChunk("invalid element size \(size)")
            }
            offsets.append(offsets[i] + size)
        }
        guard offsets[count] <= limit - position else {
            throw KlibFormatError.corruptChunk("element data exceeds chunk size")
        }
        return offsets.map { $0 + (position - start) }
    }
}
