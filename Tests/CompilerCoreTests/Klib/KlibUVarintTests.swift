@testable import CompilerCore
import Testing

@Suite
struct KlibUVarintTests {
    @Test
    func classifiesEveryFifthByte() throws {
        for fifth in UInt8.min ... UInt8.max {
            let bytes: [UInt8] = [0xAA, 0xFF, 0xFF, 0xFF, 0xFF, fifth, 0]
            if fifth < 16 {
                let decoded = try KlibChunkIO.readUVarint(bytes, at: 1)
                #expect(decoded.value == ((UInt32(fifth) << 28) | 0x0FFF_FFFF))
                #expect(decoded.next == 6)
            } else {
                #expect(throws: KlibFormatError.corruptChunk("uvarint exceeds 32 bits at offset 1")) {
                    _ = try KlibChunkIO.readUVarint(bytes, at: 1)
                }
            }
        }
    }

    @Test
    func respectsExclusiveEndAndReportsAbsoluteOffsets() throws {
        let bytes: [UInt8] = [0xAA, 0x80, 0x80, 0x80, 0x80, 0]
        for end in 1 ... 5 {
            #expect(throws: KlibFormatError.corruptChunk("truncated uvarint at offset 1")) {
                _ = try KlibChunkIO.readUVarint(bytes, at: 1, end: end)
            }
        }
        let decoded = try KlibChunkIO.readUVarint(bytes, at: 1, end: 6)
        #expect(decoded.value == 0)
        #expect(decoded.next == 6)
        let earlyTerminator = try KlibChunkIO.readUVarint([0xAA, 42, 0xFF, 0xFF, 0xFF, 0xFF], at: 1)
        #expect(earlyTerminator.value == 42)
        #expect(earlyTerminator.next == 2)
        #expect(throws: KlibFormatError.corruptChunk("truncated uvarint at offset 6")) {
            _ = try KlibChunkIO.readUVarint(bytes, at: bytes.count)
        }
    }

    @Test
    func reportsInvalidBoundsBeforeDecoding() {
        let bytes: [UInt8] = [1]
        let bounds: [(Int, Int?)] = [(-1, nil), (0, -1), (0, 2), (1, 0), (Int.min, 1), (Int.max, nil)]
        for (offset, end) in bounds {
            #expect(throws: KlibFormatError.corruptChunk("invalid uvarint bounds at offset \(offset)")) {
                _ = try KlibChunkIO.readUVarint(bytes, at: offset, end: end)
            }
        }
    }

    @Test
    func reportsAnEarlierInvalidSizeBeforeVarintOverflow() {
        let overflow: [UInt8] = [0x80, 0x80, 0x80, 0x80, 0x80]
        let header: [UInt8] = [0xFF, 0xFF, 0xFF, 0xFE]
        #expect(throws: KlibFormatError.corruptChunk("invalid element size 127")) {
            _ = try KlibIrTable(bytes: header + [127] + overflow)
        }
        #expect(throws: KlibFormatError.corruptChunk("uvarint exceeds 32 bits at offset 5")) {
            _ = try KlibIrTable(bytes: header + [0] + overflow)
        }
    }
}
