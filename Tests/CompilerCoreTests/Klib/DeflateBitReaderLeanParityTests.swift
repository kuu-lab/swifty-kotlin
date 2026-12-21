@testable import CompilerCore
import Testing

@Suite
struct DeflateBitReaderLeanParityTests {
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
