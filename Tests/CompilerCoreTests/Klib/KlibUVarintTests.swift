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

    @Test
    func matchesLegacyAcrossDeterministicRandomWindows() throws {
        var state: UInt64 = 0x2F6E_2B1D_5A41_5014
        func sample() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1
            return state >> 32
        }

        for _ in 0 ..< 20_000 {
            let count = Int(sample() % 17)
            let bytes = (0 ..< count).map { _ in UInt8(truncatingIfNeeded: sample()) }
            let offset = Int(sample() % UInt64(count + 3)) - 1
            let end = sample() % 3 == 0 ? nil : Int(sample() % UInt64(count + 3)) - 1
            let expected = legacyRead(bytes, offset: offset, end: end)
            let actual: Result<Decoded, KlibFormatError>
            do {
                let decoded = try KlibChunkIO.readUVarint(bytes, at: offset, end: end)
                actual = .success(Decoded(value: decoded.value, next: decoded.next))
            } catch let error as KlibFormatError {
                actual = .failure(error)
            }
            #expect(actual == expected, "bytes: \(bytes), offset: \(offset), end: \(String(describing: end))")
        }
    }

    private struct Decoded: Equatable {
        let value: UInt32
        let next: Int
    }

    private func legacyRead(_ bytes: [UInt8], offset: Int, end: Int?) -> Result<Decoded, KlibFormatError> {
        let limit = end ?? bytes.count
        guard offset >= 0, offset <= limit, limit <= bytes.count else {
            return .failure(.corruptChunk("invalid uvarint bounds at offset \(offset)"))
        }
        var value: UInt32 = 0
        var shift: UInt32 = 0
        for position in offset ..< limit {
            let byte = bytes[position]
            guard shift < 28 || byte & 0xF0 == 0 else {
                return .failure(.corruptChunk("uvarint exceeds 32 bits at offset \(offset)"))
            }
            value |= UInt32(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                return .success(Decoded(value: value, next: position + 1))
            }
            shift += 7
        }
        return .failure(.corruptChunk("truncated uvarint at offset \(offset)"))
    }
}
