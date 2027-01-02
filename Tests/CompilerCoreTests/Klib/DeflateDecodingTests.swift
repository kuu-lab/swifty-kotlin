#if canImport(zlib)
import zlib
#endif
@testable import CompilerCore
import Testing

@Suite
struct DeflateDecoderContractTests {}

extension DeflateDecoderContractTests {
    @Test
    func typedStoredBlockPlanPreservesFieldsAndFailureStatuses() throws {
        let result = try #require(LeanParser.klibStoredBlock(KlibStoredBlockInput(
            bitCount: 5, index: 1, inputCount: 7, outputRemaining: 2,
            lenLo: 2, lenHi: 0, nlenLo: 253, nlenHi: 255
        )))
        #expect(result.status == 0)
        #expect(result.alignedPosition == 1 && result.length == 2)
        #expect(result.copyStart == 5 && result.copyEnd == 7 && result.nextPosition == 7)
        let cases: [(UInt64, UInt64, UInt64, UInt64)] = [
            (6, 2, 253, 1), // truncated payload
            (7, 2, 0, 2), // LEN/NLEN mismatch
            (6, 1, 253, 3), // output limit takes precedence over truncated payload
        ]
        for (inputCount, remaining, nlen, status) in cases {
            let failure = try #require(LeanParser.klibStoredBlock(KlibStoredBlockInput(
                bitCount: 5, index: 1, inputCount: inputCount, outputRemaining: remaining,
                lenLo: 2, lenHi: 0, nlenLo: nlen, nlenHi: 255
            )))
            #expect(failure.status == status)
        }
        #expect(LeanParser.klibStoredBlock(KlibStoredBlockInput(
            bitCount: 5, index: 8, inputCount: 7, outputRemaining: 2,
            lenLo: 2, lenHi: 0, nlenLo: 253, nlenHi: 255
        )) == nil)
    }

    @Test
    func storedBlockLimitPrecedesTruncatedPayload() {
        let truncated: [UInt8] = [0x01, 0x02, 0x00, 0xFD, 0xFF, 0x41]
        #expect(throws: KlibFormatError.sizeMismatch("deflate output exceeds declared size 1")) {
            try Inflater.inflate(truncated[...], uncompressedSize: 1)
        }
    }

    @Test
    func overlappingFixedBlockMatchesZlibAtTheOutputLimit() throws {
        let compressed: [UInt8] = [0x73, 0x74, 0x1A, 0x85, 0xD8, 0x21, 0x00]
        let expected = Array(String(repeating: "AB", count: 141).utf8)
        try Self.checkInflate(compressed, expected: expected)
    }

    @Test
    func maximumDistanceAndLengthMatchZlibAtTheOutputLimit() throws {
        let history = (0 ..< 32_768).map { UInt8(truncatingIfNeeded: ($0 * 23) ^ ($0 >> 3)) }
        let storedHeader: [UInt8] = [0x00, 0x00, 0x80, 0xFF, 0x7F]
        let finalFixedBlock: [UInt8] = [0x1B, 0xF9, 0xF7, 0xFF, 0x03, 0x00]
        let compressed = storedHeader + history + finalFixedBlock
        try Self.checkInflate(compressed, expected: history + history.prefix(258))
    }

    @Test
    func repeatedBackReferencesExpandOneMiB() throws {
        // Raw DEFLATE of 524288 repetitions of "AB", independently checked
        // against zlib. Keep the compressed fixture small and deterministic.
        let prefix: [UInt8] = [
            0xED, 0xC2, 0x31, 0x0D, 0, 0, 0, 0x02, 0xA0,
            0x6C, 0xDA, 0x3F, 0x94, 0x21, 0x7C, 0x19, 0xA4, 0x01,
        ]
        let compressed = prefix + Array(repeating: UInt8(0), count: 1015) + [0xB8, 0x0C]
        let expected = Array(String(repeating: "AB", count: 524_288).utf8)
        try Self.checkInflate(compressed, expected: expected)
    }

    @Test
    func overlapCopyBoundsWithOmittedHistory() {
        let history = (0 ..< 32_768).map { UInt8(truncatingIfNeeded: ($0 * 23) ^ ($0 >> 3)) }
        let output = [UInt8](repeating: 0xEE, count: 128) + history
        let limit = output.count + 258
        #expect(LeanParser.klibOverlapCopy(length: 258, distance: 32_768, outputLimit: limit, output: output)
            == .success(Array(history.prefix(258))))
        #expect(LeanParser.klibOverlapCopy(length: 5, distance: 2, outputLimit: output.count + 5, output: output)
            == .success([history[history.count - 2], history[history.count - 1],
                         history[history.count - 2], history[history.count - 1], history[history.count - 2]]))
        #expect(LeanParser.klibOverlapCopy(length: 258, distance: 32_768, outputLimit: limit - 1, output: output)
            == .outputLimitExceeded)
        #expect(LeanParser.klibOverlapCopy(length: 1, distance: output.count + 1, outputLimit: 0, output: output)
            == .distanceExceedsOutput)
        #expect(LeanParser.klibOverlapCopy(length: 1, distance: 0, outputLimit: 0, output: output)
            == .distanceExceedsOutput)
        #expect(LeanParser.klibOverlapCopy(length: 1, distance: 32_769, outputLimit: limit, output: output)
            == .distanceExceedsOutput)
        #expect(LeanParser.klibOverlapCopy(length: 1, distance: 2, outputLimit: 0, output: output)
            == .outputLimitExceeded)
    }

    @Test(arguments: [
        ([0x1B, 0x03] as [UInt8], 0, KlibFormatError.corruptDeflateStream("invalid length symbol 286")),
        ([0x1B, 0x07], 0, .corruptDeflateStream("invalid length symbol 287")),
        ([0x73, 0x04, 0x3E, 0x00], 1, .corruptDeflateStream("no matching Huffman code")),
        ([0x73, 0x04, 0x7E, 0x00], 1, .corruptDeflateStream("no matching Huffman code")),
        ([0x9B, 0x30, 0x02], 1, .corruptDeflateStream("unexpected end of input")),
        ([0x73, 0x04, 0x5E], 1, .corruptDeflateStream("unexpected end of input")),
        ([0x73, 0x1C, 0x85, 0x00], 1, .corruptDeflateStream("distance 2 exceeds output")),
        ([0x73, 0x1C, 0x05], 1, .sizeMismatch("deflate output exceeds declared size 1")),
        ([0x73, 0x1C, 0x05], 259, .corruptDeflateStream("unexpected end of input")),
    ])
    func preservesBackReferenceErrorOrder(
        _ compressed: [UInt8],
        _ limit: Int,
        _ expected: KlibFormatError
    ) {
        #expect(throws: expected) {
            try Inflater.inflate(compressed[...], uncompressedSize: limit)
        }
    }

    private static func checkInflate(_ compressed: [UInt8], expected: [UInt8]) throws {
        let output = try Inflater.inflate(compressed[...], uncompressedSize: expected.count)
        #expect(output == expected)
        let limit = expected.count - 1
        #expect(throws: KlibFormatError.sizeMismatch("deflate output exceeds declared size \(limit)")) {
            try Inflater.inflate(compressed[...], uncompressedSize: limit)
        }
        #if canImport(zlib)
        #expect(try systemInflate(compressed, size: expected.count) == output)
        #endif
    }

    #if canImport(zlib)
    private static func systemInflate(_ compressed: [UInt8], size: Int) throws -> [UInt8] {
        var stream = z_stream()
        let setup = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        try #require(setup == Z_OK)
        defer { inflateEnd(&stream) }

        var output = [UInt8](repeating: 0, count: size)
        let status = compressed.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                stream.next_in = UnsafeMutablePointer(mutating: inputBuffer.baseAddress)
                stream.avail_in = UInt32(inputBuffer.count)
                stream.next_out = outputBuffer.baseAddress
                stream.avail_out = UInt32(outputBuffer.count)
                return zlib.inflate(&stream, Z_FINISH)
            }
        }
        try #require(status == Z_STREAM_END)
        try #require(stream.total_out == size)
        return output
    }
    #endif
}

extension DeflateDecoderContractTests {
    private func expectState(
        _ reader: Inflater.BitReader,
        index: Int,
        count: Int,
        buffer: UInt64,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        #expect(reader.state.index == index, sourceLocation: sourceLocation)
        #expect(reader.state.count == count, sourceLocation: sourceLocation)
        #expect(reader.state.buffer == buffer, sourceLocation: sourceLocation)
    }

    @Test(arguments: 0 ... 7, 0 ... 32)
    func readsWidthsAtEveryBitOffset(offset: Int, width: Int) throws {
        let bytes: [UInt8] = [0xFF, 0xAB, 0xC6, 0x05, 0xFE, 0x91, 0xFF]
        var reader = Inflater.BitReader(bytes: bytes[1..<6])
        // The five fixture bytes as one least-significant-bit-first word.
        // Check direct bit windows, without a second rolling bit reader.
        let word: UInt64 = 0x91FE05C6AB
        func window(_ start: Int, _ count: Int) -> UInt64 {
            (word >> start) & ((UInt64(1) << count) - 1)
        }
        func expectWindowState(_ read: Int, through end: Int, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
            let index = (end + 7) / 8
            let count = index * 8 - read
            expectState(reader, index: index, count: count, buffer: window(read, count),
                        sourceLocation: sourceLocation)
        }

        #expect(try reader.bits(offset) == Int(window(0, offset)))
        expectWindowState(offset, through: offset)
        #expect(try reader.peek(width) == Int(window(offset, width)))
        expectWindowState(offset, through: offset + width)
        #expect(try reader.peek(width) == Int(window(offset, width)))
        expectWindowState(offset, through: offset + width)
        try reader.consume(width)
        expectWindowState(offset + width, through: offset + width)
        #expect(try reader.bits(8 - offset) == Int(window(offset + width, 8 - offset)))
        expectWindowState(width + 8, through: width + 8)

        try reader.setBytePosition(0)
        expectState(reader, index: 0, count: 0, buffer: 0)
        #expect(try reader.bits(offset) == Int(window(0, offset)))
        expectWindowState(offset, through: offset)
        #expect(try reader.bits(width) == Int(window(offset, width)))
        expectWindowState(offset + width, through: offset + width)
        #expect(try reader.bits(8 - offset) == Int(window(offset + width, 8 - offset)))
        expectWindowState(width + 8, through: width + 8)
    }

    @Test
    func fullWidthPeekCanRetainThirtyNineBitsWithoutConsumingTheNextByte() throws {
        let bytes: [UInt8] = [0x00, 0xFE, 0xFF, 0xFF, 0xFF, 0xFF, 0x81, 0x00]
        var reader = Inflater.BitReader(bytes: bytes[1..<7])
        #expect(try reader.bits(1) == 0)
        #expect(try reader.peek(32) == 0xFFFF_FFFF)
        expectState(reader, index: 5, count: 39, buffer: 0x7F_FFFF_FFFF)
        try reader.consume(39)
        expectState(reader, index: 5, count: 0, buffer: 0)
        #expect(try reader.peek(32) == nil)
        expectState(reader, index: 6, count: 8, buffer: 0x81)
        #expect(try reader.bits(8) == 0x81)
    }

    @Test
    func retainsPrefetchedBytesAfterTruncatedPeekAndRead() throws {
        let bytes: [UInt8] = [0xA5, 0xFF, 0x80]
        var reader = Inflater.BitReader(bytes: bytes[...])
        #expect(try reader.bits(3) == 5)
        expectState(reader, index: 1, count: 5, buffer: 0x14)
        #expect(try reader.peek(32) == nil)
        expectState(reader, index: 3, count: 21, buffer: 0x101FF4)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try reader.bits(22)
        }
        expectState(reader, index: 3, count: 21, buffer: 0x101FF4)
        #expect(try reader.peek(21) == 0x101FF4)
        expectState(reader, index: 3, count: 21, buffer: 0x101FF4)
        #expect(try reader.bits(21) == 0x101FF4)
        expectState(reader, index: 3, count: 0, buffer: 0)
        #expect(try reader.peek(0) == 0)
        expectState(reader, index: 3, count: 0, buffer: 0)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try reader.bits(1)
        }
        expectState(reader, index: 3, count: 0, buffer: 0)

        var empty = Inflater.BitReader(bytes: bytes[..<0])
        #expect(try empty.bits(0) == 0)
        expectState(empty, index: 0, count: 0, buffer: 0)
        try empty.setBytePosition(0)
        expectState(empty, index: 0, count: 0, buffer: 0)
        #expect(try empty.peek(1) == nil)
        expectState(empty, index: 0, count: 0, buffer: 0)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try empty.bits(32)
        }
        expectState(empty, index: 0, count: 0, buffer: 0)
    }

    @Test
    func seeksRelativeToSliceAndClearsBufferedBits() throws {
        let bytes: [UInt8] = [0xFF, 0xA5, 0x12, 0x80, 0xFF]
        var reader = Inflater.BitReader(bytes: bytes[1..<4])
        #expect(try reader.peek(16) == 0x12A5)
        expectState(reader, index: 2, count: 16, buffer: 0x12A5)
        #expect(try reader.bits(5) == 5)
        expectState(reader, index: 2, count: 11, buffer: 0x95)
        try reader.setBytePosition(1)
        expectState(reader, index: 1, count: 0, buffer: 0)
        #expect(try reader.bits(16) == 0x8012)
        expectState(reader, index: 3, count: 0, buffer: 0)
        try reader.setBytePosition(0)
        expectState(reader, index: 0, count: 0, buffer: 0)
        #expect(try reader.bits(8) == 0xA5)
        expectState(reader, index: 1, count: 0, buffer: 0)
        try reader.setBytePosition(3)
        expectState(reader, index: 3, count: 0, buffer: 0)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try reader.bits(1)
        }
        expectState(reader, index: 3, count: 0, buffer: 0)
    }

    @Test
    func resumesHuffmanDecodingAfterStoredBlockInSlice() throws {
        let bytes: [UInt8] = [0xFF, 0x00, 0x01, 0x00, 0xFE, 0xFF, 0x41, 0x03, 0x00, 0xFF]
        #expect(try Inflater.inflate(bytes[1..<9], uncompressedSize: 1) == [0x41])
    }
}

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
