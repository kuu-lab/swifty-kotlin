@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ProtoReaderTests {
    // MARK: - Primitive wire types

    @Test
    func readsVarintsAndFixedValues() throws {
        // field 1 varint 150; field 2 fixed64; field 3 fixed32
        var bytes: [UInt8] = [0x08, 0x96, 0x01]
        bytes.append(0x11) // field 2, wire 1
        bytes += [0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00]
        bytes.append(0x1D) // field 3, wire 5
        bytes += [0x78, 0x56, 0x34, 0x12]

        let proto = try ProtoFields(bytes)
        #expect(proto.int32(1) == 150)
        #expect(proto.fixed64(2) == 0x0000_0002_0000_0001)
        #expect(proto.fixed32(3) == 0x1234_5678)
    }

    @Test
    func readsNegativeInt32Varint() throws {
        // field 1 = -1 as a sign-extended 10-byte varint.
        var bytes: [UInt8] = [0x08]
        bytes += [UInt8](repeating: 0xFF, count: 9) + [0x01]
        let proto = try ProtoFields(bytes)
        #expect(proto.int32(1) == -1)
    }

    @Test
    func readsLengthDelimitedStringAndNestedMessage() throws {
        // field 2 = "hi"; field 4 = nested { field 1 varint 7 }
        let bytes: [UInt8] = [
            0x12, 0x02, 0x68, 0x69,
            0x22, 0x02, 0x08, 0x07,
        ]
        let proto = try ProtoFields(bytes)
        #expect(proto.string(2) == "hi")
        let nested = try proto.message(4)
        #expect(nested?.int32(1) == 7)
    }

    @Test
    func packedAndUnpackedVarintListsMerge() throws {
        // field 1 packed [3, 270]; field 1 again unpacked 5 — same field
        // number may appear with both encodings.
        let bytes: [UInt8] = [
            0x0A, 0x03, 0x03, 0x8E, 0x02,
            0x08, 0x05,
        ]
        let proto = try ProtoFields(bytes)
        #expect(try proto.int32List(1) == [3, 270, 5])
    }

    @Test
    func lastValueWinsForNonRepeatedFields() throws {
        let bytes: [UInt8] = [0x08, 0x01, 0x08, 0x02]
        let proto = try ProtoFields(bytes)
        #expect(proto.int32(1) == 2)
    }

    @Test
    func rejectsTruncatedInput() {
        #expect(throws: KlibFormatError.self) {
            _ = try ProtoFields([0x12, 0x05, 0x68]) // length 5, only 1 byte
        }
        #expect(throws: KlibFormatError.self) {
            _ = try ProtoFields([0x08, 0x80]) // unterminated varint
        }
    }

    @Test
    func rejectsZeroFieldNumber() {
        #expect(throws: KlibFormatError.self) {
            _ = try ProtoFields([0x00, 0x01])
        }
    }

    @Test
    func rejectsOverflowingVarintsAndLengths() {
        let invalidMessages: [[UInt8]] = [
            [0x08] + Array(repeating: 0xFF, count: 9) + [0x02],
            [0x12] + Array(repeating: 0xFF, count: 9) + [0x01],
            [0x12, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F],
            [0x80, 0x80, 0x80, 0x80, 0x10, 0x00],
        ]
        for bytes in invalidMessages {
            #expect(throws: KlibFormatError.self) { _ = try ProtoFields(bytes) }
        }
    }

    @Test
    func productReaderPreservesFieldOrderAndByteRanges() throws {
        let message: [UInt8] = [
            0x0A, 0x02, 0xAA, 0xBB, // Field 1, length-delimited.
            0x08, 0x07, // Field 1, varint.
            0x0A, 0x01, 0xCC, // Field 1, length-delimited.
        ]
        let proto = try ProtoFields(message)
        let values = proto.wireValues(1)
        #expect(values.count == 3)
        guard case .bytes(let first) = values[0],
              case .varint(let scalar) = values[1],
              case .bytes(let second) = values[2] else {
            Issue.record("unexpected wire values: \(values)")
            return
        }
        #expect(Array(first) == [0xAA, 0xBB])
        #expect(scalar == 7)
        #expect(Array(second) == [0xCC])
    }

    @Test
    func readsLittleEndianKnownVectors() throws {
        let bytes: [UInt8] = [0x01, 0x02, 0x03, 0x80]
        var cursor = ProtoCursor(bytes[...])
        #expect(try cursor.readFixed32() == 0x8003_0201)
        #expect(cursor.isAtEnd)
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
}
