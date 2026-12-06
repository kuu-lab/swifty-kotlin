@testable import CompilerCore
import Testing

@Suite
struct ProtoFixed64LeanParityTests {
    @Test
    func fixed64WireValuesMatchLegacyByteForByte() throws {
        let fixture: [UInt8] = [
            0xCC, 0xCC,
            0x11, 0x08, 0x07, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01,
            0x11, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x80,
            0x11, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
            0x18, 0x2A,
        ]
        let message = fixture.dropFirst(2)
        let fields = try ProtoFields(message)
        var cursor = ProtoCursor(message)
        for field in fields.wireValues(2) {
            #expect(try cursor.readVarint() == 0x11)
            let start = cursor.position
            let expected = (0 ..< 8).reduce(UInt64(0)) { value, index in
                value | (UInt64(message[start + index]) << (8 * index))
            }
            let actual = try cursor.readFixed64()
            #expect(actual == expected)
            #expect(cursor.position == start + 8)
            #expect(field == .fixed64(expected))
            let wireBytes = message[start ..< cursor.position]
            #expect(withUnsafeBytes(of: actual.littleEndian) { Array($0) } == Array(wireBytes))
        }
        #expect(fields.wireValues(2).count == 3)
        #expect(try cursor.readVarint() == 0x18)
        #expect(try cursor.readVarint() == 0x2A)
        #expect(fields.varint(3) == 0x2A)
        #expect(cursor.isAtEnd)
    }

    @Test
    func truncatedReadsLeaveCursorInPlace() throws {
        let field: [UInt8] = [0xCC, 0x11, 1, 2, 3, 4, 5, 6, 7]
        for remaining in 0 ..< 8 {
            let message = field.dropFirst().prefix(1 + remaining)
            var cursor = ProtoCursor(message)
            #expect(try cursor.readVarint() == 0x11)
            let start = cursor.position
            #expect(throws: KlibFormatError.corruptProto("truncated fixed64")) {
                try cursor.readFixed64()
            }
            #expect(cursor.position == start)
            #expect(throws: KlibFormatError.corruptProto("truncated fixed64")) {
                try ProtoFields(message)
            }
        }
    }

    @Test
    func outOfRangeOffsetsAreDistinctFromEndOfSlice() throws {
        let bytes: [UInt8] = [0xCC, 0xCC, 1, 2, 3, 4, 5, 6, 7, 8]
        let slice = bytes.dropFirst(2)
        #expect(throws: KlibFormatError.corruptProto("truncated fixed64")) {
            try LeanParser.decodeProtoFixed64(slice, at: slice.endIndex)
        }
        for position in [Int.min, slice.startIndex - 1, slice.endIndex + 1, Int.max] {
            #expect(throws: KlibFormatError.corruptProto("fixed64 offset out of range")) {
                try LeanParser.decodeProtoFixed64(slice, at: position)
            }
        }

        let direct = try #require(LeanParser.runScan(ProtoFixed64Input(bytes: bytes, offset: 2)))
        #expect(direct.outcome == 0)
        #expect(direct.consumed == 8)
        #expect(direct.value == 0x0807_0605_0403_0201)
    }
}
