@testable import CompilerCore
import Testing

@Suite
struct DeflateBitReaderLeanParityTests {
    private enum Operation {
        case peek(Int)
        case consume(Int)
        case bits(Int)
        case seek(Int)
    }

    private struct SwiftOracle {
        let bytes: ArraySlice<UInt8>
        var index = 0
        var count = 0
        var buffer: UInt64 = 0

        mutating func peek(_ width: Int) -> Int? {
            while count < width {
                guard index < bytes.count else { return nil }
                buffer |= UInt64(bytes[bytes.startIndex + index]) << count
                index += 1
                count += 8
            }
            return Int(buffer & ((1 << width) - 1))
        }

        mutating func consume(_ width: Int) {
            buffer >>= width
            count -= width
        }

        mutating func seek(_ offset: Int) {
            index = offset
            count = 0
            buffer = 0
        }
    }

    private func compare(_ bytes: ArraySlice<UInt8>, _ operations: [Operation]) throws {
        var reader = Inflater.BitReader(bytes: bytes)
        var oracle = SwiftOracle(bytes: bytes)
        for operation in operations {
            switch operation {
            case let .peek(width):
                let expected = oracle.peek(width)
                #expect(try reader.peek(width) == expected)
            case let .consume(width):
                oracle.consume(width)
                try reader.consume(width)
            case let .bits(width):
                if let expected = oracle.peek(width) {
                    oracle.consume(width)
                    #expect(try reader.bits(width) == expected)
                } else {
                    #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
                        _ = try reader.bits(width)
                    }
                }
            case let .seek(offset):
                oracle.seek(offset)
                try reader.setBytePosition(offset)
            }
            #expect(reader.state.index == oracle.index)
            #expect(reader.state.count == oracle.count)
            #expect(reader.state.buffer == oracle.buffer)
        }
    }

    @Test(arguments: 0 ... 7, 0 ... 32)
    func readsWidthsAtEveryBitOffset(offset: Int, width: Int) throws {
        let bytes: [UInt8] = [0xFF, 0xAB, 0xC6, 0x05, 0xFE, 0x91, 0xFF]
        try compare(bytes[1..<6], [
            .bits(offset), .peek(width), .peek(width), .consume(width), .bits(8 - offset),
            .seek(0), .bits(offset), .bits(width), .bits(8 - offset),
        ])
    }

    @Test
    func retainsPrefetchedBytesAfterTruncatedPeekAndRead() throws {
        let bytes: [UInt8] = [0xA5, 0xFF, 0x80]
        try compare(bytes[...], [
            .bits(3), .peek(32), .bits(22), .peek(21), .bits(21), .peek(0), .bits(1),
        ])
        try compare(bytes[..<0], [.bits(0), .seek(0), .peek(1), .bits(32)])
    }

    @Test
    func seeksRelativeToSliceAndClearsBufferedBits() throws {
        let bytes: [UInt8] = [0xFF, 0xA5, 0x12, 0x80, 0xFF]
        try compare(bytes[1..<4], [
            .peek(16), .bits(5), .seek(1), .bits(16), .seek(0), .bits(8), .seek(3), .bits(1),
        ])
    }

    @Test
    func resumesHuffmanDecodingAfterStoredBlockInSlice() throws {
        let bytes: [UInt8] = [0xFF, 0x00, 0x01, 0x00, 0xFE, 0xFF, 0x41, 0x03, 0x00, 0xFF]
        #expect(try Inflater.inflate(bytes[1..<9], uncompressedSize: 1) == [0x41])
    }
}
