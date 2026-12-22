#if canImport(zlib)
import zlib
#endif
@testable import CompilerCore
import Testing

@Suite
struct DeflateDecoderContractTests {}

extension DeflateDecoderContractTests {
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
