@testable import CompilerCore
import Testing
#if canImport(zlib)
import zlib
#endif

@Suite
struct DeflateBackReferenceLeanParityTests {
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
