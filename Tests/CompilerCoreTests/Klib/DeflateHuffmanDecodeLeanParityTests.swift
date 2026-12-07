@testable import CompilerCore
import Testing

@Suite
struct DeflateHuffmanDecodeLeanParityTests {
    private static func legacyDecode(
        _ table: Inflater.HuffmanTable, reader: inout Inflater.BitReader
    ) throws -> Int {
        if !table.prefixes.isEmpty, let bits = reader.peek(table.prefixLength) {
            let entry = table.prefixes[bits]
            let width = entry & 15
            if width > 0 {
                reader.consume(width)
                return entry >> 4
            }
        }
        guard table.maxLength > 0 else {
            throw KlibFormatError.corruptDeflateStream("empty Huffman table")
        }
        var code = 0
        var first = 0
        var index = 0
        for length in 1 ... table.maxLength {
            code |= try reader.bits(1)
            let count = table.counts[length]
            if code >= first && code - first < count {
                return table.symbols[index + code - first]
            }
            index += count
            first = (first + count) << 1
            code <<= 1
        }
        throw KlibFormatError.corruptDeflateStream("no matching Huffman code")
    }

    private static func outcome(_ decode: () throws -> Int) -> Result<Int, KlibFormatError>? {
        do {
            return .success(try decode())
        } catch let error as KlibFormatError {
            return .failure(error)
        } catch {
            Issue.record(error)
            return nil
        }
    }

    @discardableResult
    private static func compare(
        _ table: Inflater.HuffmanTable, bytes: ArraySlice<UInt8>, startBit: Int
    ) throws -> Result<Int, KlibFormatError>? {
        var lean = Inflater.BitReader(bytes: bytes)
        _ = try lean.bits(startBit)
        var swift = lean
        let expected = outcome { try legacyDecode(table, reader: &swift) }
        let actual = outcome { try table.decode(reader: &lean) }
        #expect(actual == expected, "bytes: \(Array(bytes)), startBit: \(startBit)")
        #expect(lean.index == swift.index)
        #expect(lean.bitCount == swift.bitCount)
        #expect(lean.bitBuffer == swift.bitBuffer)
        return actual
    }

    @Test
    func fixedTablePrefixHitsAndMissesMatchAtEachBitOffset() throws {
        let lengths = Array(repeating: 8, count: 144) + Array(repeating: 9, count: 112)
            + Array(repeating: 7, count: 24) + Array(repeating: 8, count: 8)
        let table = try Inflater.HuffmanTable(codeLengths: lengths)
        #expect(table.prefixes[0] & 15 == 7)
        #expect(table.prefixes[19] == 0)
        #expect(try Self.compare(table, bytes: [0, 0, 0][...], startBit: 0) == .success(256))
        #expect(try Self.compare(table, bytes: [19, 0, 0][...], startBit: 0) == .success(144))
        for startBit in 0 ..< 8 {
            for word in 0 ..< (1 << 9) {
                let packed = word << startBit
                let bytes: [UInt8] = [0xAA, UInt8(truncatingIfNeeded: packed), UInt8(packed >> 8), 0xBB]
                try Self.compare(table, bytes: bytes.dropFirst(), startBit: startBit)
            }
        }
    }

    @Test
    func dynamicWidthTableMatchesForEveryFifteenBitWord() throws {
        let table = try Inflater.HuffmanTable(codeLengths: [0] + Array(1 ... 15) + [15])
        for word in 0 ..< (1 << 15) {
            let bytes = [UInt8(truncatingIfNeeded: word), UInt8(word >> 8), 0xAA]
            try Self.compare(table, bytes: bytes[...], startBit: 0)
        }
    }

    @Test
    func emptyUnmatchedAndTruncatedRemainDistinct() throws {
        let empty = try Inflater.HuffmanTable(codeLengths: [0, 0])
        let incomplete = try Inflater.HuffmanTable(codeLengths: [0, 1, 15])
        let longest = try Inflater.HuffmanTable(codeLengths: [15])
        let oversubscribed = try Inflater.HuffmanTable(codeLengths: [1, 1, 1])
        #expect(try Self.compare(empty, bytes: [][...], startBit: 0)
            == .failure(.corruptDeflateStream("empty Huffman table")))
        #expect(try Self.compare(incomplete, bytes: [0][...], startBit: 7) == .success(1))
        #expect(try Self.compare(incomplete, bytes: [0x80][...], startBit: 7)
            == .failure(.corruptDeflateStream("unexpected end of input")))
        #expect(try Self.compare(longest, bytes: [0xFF, 0xFF][...], startBit: 1)
            == .failure(.corruptDeflateStream("no matching Huffman code")))
        #expect(try Self.compare(longest, bytes: [][...], startBit: 0)
            == .failure(.corruptDeflateStream("unexpected end of input")))
        #expect(oversubscribed.prefixes.isEmpty)
        #expect(try Self.compare(oversubscribed, bytes: [1][...], startBit: 0) == .success(1))
    }
}
