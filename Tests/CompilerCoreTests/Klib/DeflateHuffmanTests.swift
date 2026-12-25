@testable import CompilerCore
import Testing

@Suite
struct DeflateHuffmanTests {
    private static func checkCanonicalTable(_ lengths: [Int]) throws {
        if let invalid = lengths.first(where: { !(0 ... 15).contains($0) }) {
            #expect(throws: KlibFormatError.corruptDeflateStream("invalid code length \(invalid)")) {
                try Inflater.HuffmanTable(codeLengths: lengths)
            }
            return
        }

        let table = try Inflater.HuffmanTable(codeLengths: lengths)
        let ordered = lengths.indices.filter { lengths[$0] != 0 }.sorted {
            (lengths[$0], $0) < (lengths[$1], $1)
        }
        let longest = lengths.max() ?? 0
        let depth = min(longest, 8)
        #expect(table.counts == (0 ... 15).map { width in lengths.filter { $0 == width }.count })
        #expect(table.symbols == ordered + Array(repeating: 0, count: lengths.count - ordered.count))
        #expect(table.maxLength == longest)
        #expect(table.prefixLength == depth)

        // A canonical code of width w fills 2^(depth - w) contiguous leaves
        // of the prefix tree. In (width, symbol) order these intervals have no
        // gaps; DEFLATE reads the first bit at the least-significant wire index.
        let capacity = 1 << depth
        var end = 0
        var intervals: [(end: Int, packed: Int)] = []
        for symbol in ordered where lengths[symbol] <= depth {
            let width = lengths[symbol]
            end += 1 << (depth - width)
            intervals.append((end, (symbol << 4) | width))
        }
        let expected: [Int]
        if depth == 0 || end > capacity {
            expected = []
        } else {
            expected = (0 ..< capacity).map { slot in
                let leaf = (0 ..< depth).reduce(0) { result, bit in
                    result + ((slot >> bit) & 1) * (1 << (depth - 1 - bit))
                }
                return intervals.first { leaf < $0.end }?.packed ?? 0
            }
        }
        #expect(table.prefixes == expected, "lengths: \(lengths)")
    }

    @Test
    func tableMatchesCanonicalCodeSpecification() throws {
        let fixedLiteral = Array(repeating: 8, count: 144) + Array(repeating: 9, count: 112)
            + Array(repeating: 7, count: 24) + Array(repeating: 8, count: 8)
        let fixedDistance = Array(repeating: 5, count: 30)
        let firstOverflowBeyondPrefix = [1] + Array(repeating: 9, count: 257)
        let completeThroughDepth15 = Array(1 ... 15) + [15]
        for lengths in [
            fixedLiteral, fixedDistance, firstOverflowBeyondPrefix, completeThroughDepth15,
            [0, 15], [0, -1, 16], [0, 16, -1], [Int.min, Int.max], [Int.max, Int.min],
        ] {
            try Self.checkCanonicalTable(lengths)
        }
        var inputs = [[Int]()]
        for _ in 0 ..< 4 {
            for lengths in inputs { try Self.checkCanonicalTable(lengths) }
            inputs = inputs.flatMap { lengths in (0 ... 4).map { lengths + [$0] } }
        }
        for lengths in inputs { try Self.checkCanonicalTable(lengths) }

        var random = UInt64(4876)
        for size in 1 ... 288 {
            let lengths = (0 ..< size).map { _ in
                random = random &* 6_364_136_223_846_793_005 &+ 1
                return Int((random >> 32) & 15)
            }
            try Self.checkCanonicalTable(lengths)
        }
    }

    @Test
    func emptyDistanceAndMissingCodePreserveLegacyBehavior() throws {
        let emptyDistance: [UInt8] = [0x05, 0xC0, 0x01, 0x05, 0, 0, 0, 0, 0xA0, 0xFF, 0xAF, 0x03]
        let missingCode = Array(emptyDistance.dropLast()) + [0x13]
        let backReference: [UInt8] = [0x0D, 0xC0, 0x01, 0x05, 0, 0, 0, 0, 0xA0, 0xFF, 0xAF, 0x4B]
        #expect(try Inflater.inflate(emptyDistance[...]).isEmpty)
        #expect(throws: KlibFormatError.corruptDeflateStream("no matching Huffman code")) {
            try Inflater.inflate(missingCode[...])
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("empty Huffman table")) {
            try Inflater.inflate(backReference[...])
        }
    }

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

extension DeflateHuffmanTests {
    @Test func generatedDirectDecodePreservesTagsAndRejectsShortBuffers() {
        switch LeanParser.decodeDeflateHuffman(counts: [0, 1], word: 0, available: 1, maxLength: 1) {
        case .symbol(let index, let width):
            #expect(index == 0)
            #expect(width == 1)
        default: Issue.record("expected one-bit symbol")
        }
        switch LeanParser.decodeDeflateHuffman(counts: [0, 1], word: 1, available: 1, maxLength: 1) {
        case .noMatch(let width): #expect(width == 1)
        default: Issue.record("expected no matching code")
        }
        switch LeanParser.decodeDeflateHuffman(counts: [0, 1], word: 0, available: 0, maxLength: 1) {
        case .truncated(let width): #expect(width == 0)
        default: Issue.record("expected truncated code")
        }
        switch LeanParser.decodeDeflateHuffman(counts: [0], word: 0, available: 0, maxLength: 0) {
        case .empty: break
        default: Issue.record("expected empty table")
        }
        #expect(LeanParser.decodeDeflateHuffman(counts: [], word: 0, available: 0, maxLength: 0) == nil)
        #expect(LeanParser.decodeDeflateHuffman(counts: [0], word: 0, available: 1, maxLength: 1) == nil)
    }
}
