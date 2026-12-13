@testable import CompilerCore
import Testing

@Suite
struct DeflateHuffmanDecodeLeanParityTests {
    @Test
    func emptyUnmatchedAndTruncatedRemainDistinct() throws {
        let empty = try Inflater.HuffmanTable(codeLengths: [0, 0])
        let incomplete = try Inflater.HuffmanTable(codeLengths: [0, 1, 15])
        let longest = try Inflater.HuffmanTable(codeLengths: [15])
        let oversubscribed = try Inflater.HuffmanTable(codeLengths: [1, 1, 1])
        #expect(throws: KlibFormatError.corruptDeflateStream("empty Huffman table")) {
            _ = try decode(empty, bytes: [], startBit: 0)
        }
        #expect(try decode(incomplete, bytes: [0], startBit: 7) == 1)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try decode(incomplete, bytes: [0x80], startBit: 7)
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("no matching Huffman code")) {
            _ = try decode(longest, bytes: [0xFF, 0xFF], startBit: 1)
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try decode(longest, bytes: [], startBit: 0)
        }
        #expect(oversubscribed.prefixes.isEmpty)
        #expect(try decode(oversubscribed, bytes: [1], startBit: 0) == 1)
    }

    private func decode(_ table: Inflater.HuffmanTable, bytes: [UInt8], startBit: Int) throws -> Int {
        var reader = Inflater.BitReader(bytes: bytes[...])
        _ = try reader.bits(startBit)
        return try table.decode(reader: &reader)
    }
}
