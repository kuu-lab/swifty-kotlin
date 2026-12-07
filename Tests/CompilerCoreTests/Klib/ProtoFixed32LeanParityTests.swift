@testable import CompilerCore
import Testing

@Suite
struct ProtoFixed32LeanParityTests {
    @Test
    func readsLittleEndianKnownVectors() throws {
        let vectors: [([UInt8], UInt32)] = [
            ([0x78, 0x56, 0x34, 0x12], 0x1234_5678),
            ([0x01, 0x02, 0x03, 0x80], 0x8003_0201),
            ([0xFF, 0xFF, 0xFF, 0xFF], .max),
            ([0x00, 0x00, 0x00, 0x00], 0),
        ]
        for (bytes, expected) in vectors {
            var cursor = ProtoCursor(bytes[...])
            #expect(try cursor.readFixed32() == expected)
            #expect(cursor.isAtEnd)
        }
    }

    @Test
    func matchesLegacyAtEveryOffsetInANonzeroStartSlice() throws {
        let storage: [UInt8] = [0xFF, 0xEE, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xFF]
        let slice = storage[2 ..< 9]
        for offset in 0...slice.count {
            var cursor = ProtoCursor(slice)
            _ = try cursor.readBytes(offset)
            var legacyPosition = cursor.position
            let expected = legacyReadFixed32(slice, at: &legacyPosition)
            let actual: Result<UInt32, KlibFormatError>
            do {
                actual = .success(try cursor.readFixed32())
            } catch let error as KlibFormatError {
                actual = .failure(error)
            }
            #expect(actual == expected)
            #expect(cursor.position == legacyPosition)
        }
    }

    @Test(arguments: 0 ..< 4)
    func truncatedTailDoesNotAdvanceCursor(tailLength: Int) throws {
        let storage: [UInt8] = [0xFF, 0x78, 0x56, 0x34, 0x12, 0xAA, 0xBB, 0xCC, 0xDD]
        var cursor = ProtoCursor(storage[1 ..< 5 + tailLength])
        #expect(try cursor.readFixed32() == 0x1234_5678)
        let tailStart = cursor.position
        for _ in 0 ..< 2 {
            #expect(throws: KlibFormatError.corruptProto("truncated fixed32")) {
                try cursor.readFixed32()
            }
            #expect(cursor.position == tailStart)
        }
        #expect(try cursor.readBytes(tailLength).elementsEqual(storage[5 ..< 5 + tailLength]))
    }

    @Test
    func generatedScanReturnsConsumptionOnlyOnSuccess() throws {
        let full = try #require(LeanParser.runScan(ProtoFixed32Input(bytes: [0x78, 0x56, 0x34, 0x12, 0xFF])))
        #expect(full.success)
        #expect(full.consumed == 4)
        #expect(full.value == 0x1234_5678)

        let short = try #require(LeanParser.runScan(ProtoFixed32Input(bytes: [0x78, 0x56, 0x34])))
        #expect(!short.success)
        #expect(short.consumed == 0)
    }

    private func legacyReadFixed32(
        _ bytes: ArraySlice<UInt8>, at position: inout Int
    ) -> Result<UInt32, KlibFormatError> {
        guard position + 4 <= bytes.endIndex else {
            return .failure(.corruptProto("truncated fixed32"))
        }
        var value: UInt32 = 0
        for index in 0 ..< 4 {
            value |= UInt32(bytes[position + index]) << (8 * index)
        }
        position += 4
        return .success(value)
    }
}
