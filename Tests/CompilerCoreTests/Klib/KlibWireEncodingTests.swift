@testable import CompilerCore
import Testing
import RuntimeABI
import Foundation

struct KlibBinaryEncodingTests {
    @Test
    func sharedUInt64LittleEndianWriterPreservesEveryByteAndPrefix() {
        let cases: [(UInt64, [UInt8])] = [
            (0, [0, 0, 0, 0, 0, 0, 0, 0]),
            (1, [1, 0, 0, 0, 0, 0, 0, 0]),
            (0x0123_4567_89AB_CDEF, [0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01]),
            (0x8000_0000_0000_0000, [0, 0, 0, 0, 0, 0, 0, 0x80]),
            (UInt64.max, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]),
        ]
        var actual: [UInt8] = [0xA5]
        var expected = actual
        for (word, bytes) in cases {
            LeanParser.appendUInt64LE(&actual, word)
            expected.append(contentsOf: bytes)
            #expect(actual == expected)
        }
    }

    private static func bits(_ value: Int32) -> UInt32 { UInt32(bitPattern: value) }

    @Test
    func latticeMatchesKnownInterleavingVectors() {
        let vectors: [(Int64, UInt32, UInt32)] = [
            (0, 0, 0),
            (1, 1, 0),
            (2, 0, 1),
            (-1, UInt32.max, UInt32.max),
            (Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), 0x1234_5678, 0x9ABC_DEF0),
            (Int64(bitPattern: 0x6AAA_AAAA_AAAA_AAAA), 0x8000_0000, 0x7FFF_FFFF),
            (Int64(bitPattern: 0x5555_5555_5555_555E), 0xFFFF_FFFE, 3),
        ]
        for (code, first, second) in vectors {
            let decoded = KlibBinaryEncoding.decodeLattice(code)
            #expect(Self.bits(decoded.first) == first)
            #expect(Self.bits(decoded.second) == second)
        }
    }

    @Test
    func coordinatesMatchKnownZigZagVectors() {
        let global = KlibBinaryEncoding.decodeCoordinates(Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), usesZigZag: false)
        #expect(Self.bits(global.start) == 0x1234_5678)
        #expect(Self.bits(global.end) == 0xACF1_3568)

        let local = KlibBinaryEncoding.decodeCoordinates(Int64(bitPattern: 0x838C_8FB0_B3BC_BF40), usesZigZag: true)
        #expect(Self.bits(local.start) == 0x091A_2B3C)
        #expect(Self.bits(local.end) == 0xA3D7_0A2C)
    }

    @Test
    func packedByteDecoderRequiresExactWordCountAndSliceBounds() {
        let word: UInt64 = 0x0807_0605_0403_0201
        let tail: UInt64 = 0xFFFF_FFFF_FFFF_FF09
        let cases: [([UInt64], Int, [UInt8]?)] = [
            ([], 0, []), ([], -1, nil), ([], 1, nil),
            ([word], 0, nil), ([word], 1, [1]),
            ([word], 7, [1, 2, 3, 4, 5, 6, 7]),
            ([word], 8, [1, 2, 3, 4, 5, 6, 7, 8]),
            ([word], 9, nil), ([word, tail], 8, nil),
            ([word, tail], 9, [1, 2, 3, 4, 5, 6, 7, 8, 9]),
            ([word], Int.max, nil), ([], Int.min, nil),
        ]
        for (words, count, expected) in cases {
            #expect(LeanParser.unpackBytes(words[...], count: count) == expected)
            let slice = ([UInt64.max] + words + [UInt64.max]).dropFirst().dropLast()
            #expect(LeanParser.unpackBytes(slice, count: count) == expected)
        }
    }

    @Test
    func expressionCoordinatesUseLastVarintAndKeepZigZagMode() throws {
        // IrExpression.missing_expression (44), and protobuf varint fields 3/4.
        // The encoded value is 0x838C_8FB0_B3BC_BF40 from the known vector above.
        let operation: [UInt8] = [0xE2, 0x02, 0x00]
        let encoded: [UInt8] = [0xC0, 0xFE, 0xF2, 0x9D, 0x8B, 0xF6, 0xA3, 0xC6, 0x83, 0x01]
        let global = [UInt8(0x18)] + encoded
        let local = [UInt8(0x20)] + encoded
        let expectedGlobal = KlibCoordinates(start: 0x1234_5678, end: Int32(bitPattern: 0xACF1_3568))
        let expectedLocal = KlibCoordinates(start: 0x091A_2B3C, end: Int32(bitPattern: 0xA3D7_0A2C))

        let valid = try KlibIrDecoding.expression(ProtoFields(operation + global + local))
        #expect(valid.globalCoordinates == expectedGlobal)
        #expect(valid.localCoordinates == expectedLocal)

        let lastVarint = try KlibIrDecoding.expression(ProtoFields(
            operation + [0x1A, 0x00] + global + [0x20, 0x00] + local
        ))
        #expect(lastVarint.globalCoordinates == expectedGlobal)
        #expect(lastVarint.localCoordinates == expectedLocal)

        let wrongWireLast = try KlibIrDecoding.expression(ProtoFields(
            operation + global + [0x1A, 0x00, 0x22, 0x00]
        ))
        #expect(wrongWireLast.globalCoordinates == nil)
        #expect(wrongWireLast.localCoordinates == nil)

        let missing = try KlibIrDecoding.expression(ProtoFields(operation))
        #expect(missing.globalCoordinates == nil)
        #expect(missing.localCoordinates == nil)
    }

    @Test
    func typeProjectionMatchesKnownVectors() {
        #expect(KlibBinaryEncoding.decodeTypeProjection(0) == .star)
    }

    @Test
    func typeProjectionRoundtripsValidEncodings() {
        for typeIndex in [Int32(0), .min, -1] {
            let indexBits = UInt64(UInt32(bitPattern: typeIndex))
            for ordinal in 0 ..< 3 {
                let code = Int64(bitPattern: (indexBits << 2) | UInt64(ordinal + 1))
                let expectedVariance = KlibVariance(rawValue: ordinal)!
                #expect(
                    KlibBinaryEncoding.decodeTypeProjection(code)
                        == .type(index: typeIndex, variance: expectedVariance)
                )
            }
        }
    }
}

@Suite
struct KlibStringEncodingTests {
    @Test
    func manifestStringWordFramesPreserveOptionalAndUTF16Boundaries() {
        let cases: [(String?, [UInt64])] = [
            (nil, [0, 0]),
            ("", [1, 0]),
            ("A", [1, 1, 0x41]),
            ("A\0B", [1, 3, 0x41, 0, 0x42]),
            ("\u{00E9}", [1, 1, 0xE9]),
            ("e\u{0301}", [1, 2, 0x65, 0x301]),
            ("\u{1F600}", [1, 2, 0xD83D, 0xDE00]),
            ("\u{10FFFF}", [1, 2, 0xDBFF, 0xDFFF]),
            ("\u{E800}\u{E000}", [1, 2, 0xE800, 0xE000]),
        ]
        var actual: [UInt64] = [99]
        var expected: [UInt64] = [99]
        for (value, words) in cases {
            LeanParser.appendManifestString(value, to: &actual)
            expected.append(contentsOf: words)
            #expect(actual == expected)
        }
    }

    @Test
    func preservesSurrogatesSupplementaryScalarsAndRuntimeMarkers() throws {
        let cases: [([UInt8], [UInt16])] = [
            ([0xED, 0xA0, 0x80], [0xD800]),
            ([0xED, 0xBF, 0xBF], [0xDFFF]),
            ([0xF0, 0x90, 0x80, 0x80], [0xD800, 0xDC00]),
            ([0xF0, 0x90, 0x80, 0x81], [0xD800, 0xDC01]),
            ([0xF0, 0x9F, 0x98, 0x80], [0xD83D, 0xDE00]),
            ([0xF4, 0x8F, 0xBF, 0xBF], [0xDBFF, 0xDFFF]),
            ([0xEE, 0xA0, 0x80, 0xEE, 0x80, 0x80], [0xE800, 0xE000]),
            ([0x41, 0x00, 0x42], [0x41, 0, 0x42]),
            ([], []),
        ]
        for (bytes, units) in cases {
            #expect(try KlibStringEncoding.codeUnits(bytes[...]) == units)
            let literal = try KlibStringEncoding.literal(bytes[...])
            #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(literal) == units)
        }
    }

    @Test
    func namesDoNotEscapeLiteralMarkerCharacters() throws {
        let bytes: [UInt8] = [0xEE, 0xA0, 0x80, 0xEE, 0x80, 0x80]
        #expect(try KlibStringEncoding.text(bytes[...]) == "\u{E800}\u{E000}")
    }

    @Test
    func framedByteWordsPreserveRawUTF8AndNormalizedInputs() {
        let cases: [(String, [UInt64])] = [
            ("", [0]),
            ("A\u{0}B", [3, 65, 0, 66]),
            ("é", [2, 0xC3, 0xA9]),
            ("e\u{301}", [3, 0x65, 0xCC, 0x81]),
            ("😀", [4, 0xF0, 0x9F, 0x98, 0x80]),
        ]
        var words: [UInt64] = [42]
        for (text, expected) in cases {
            var row: [UInt64] = []
            LeanParser.appendByteWords(text.utf8, to: &row)
            #expect(row == expected)
            LeanParser.appendByteWords(text.utf8, to: &words)
        }
        #expect(words == [42] + cases.flatMap { $0.1 })
        var normalized: [UInt64] = []
        LeanParser.appendByteWords("e\u{301}".precomposedStringWithCanonicalMapping.utf8, to: &normalized)
        #expect(normalized == [2, 0xC3, 0xA9])
    }

    @Test
    func rejectsMalformedWobblyTF8() {
        let bytes: [UInt8] = [0x80]
        #expect(throws: KlibFormatError.self) { _ = try KlibStringEncoding.literal(bytes[...]) }
    }
    @Test
    func countedUTF8ReaderPreservesCursorOnSuccessAndPayloadFailure() {
        let cases: [([UInt64], Int, String?, Int)] = [
            ([], 0, nil, 0),
            ([99], 1, nil, 1),
            ([UInt64.max], 0, nil, 0),
            ([UInt64(Int.max)], 0, nil, 1),
            ([3, 65, 66], 0, nil, 1),
            ([2, 65, 256], 0, nil, 1),
            ([0], 0, "", 1),
            ([99, 3, 65, 0, 66, 42], 1, "A\u{0}B", 5),
            ([2, 0xC3, 0xA9], 0, "é", 3),
            ([1, 0xFF], 0, "\u{FFFD}", 2),
        ]
        for (words, start, expected, end) in cases {
            var offset = start
            #expect(LeanParser.readCountedUTF8(words, at: &offset) == expected)
            #expect(offset == end)
        }
    }
}

@Suite
struct KlibUVarintTests {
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
    func lastByteFieldAccessPreservesSliceTypeAndNestedErrors() throws {
        let storage: [UInt8] = [
            0xFF, // outside the nonzero-start slice
            0x0A, 0x01, 0x41, 0x0A, 0x01, 0x42, // field 1: "A", then "B"
            0x12, 0x02, 0x08, 0x07, 0x12, 0x02, 0x08, 0x09, // field 2: two nested messages
            0x1A, 0x02, 0x08, 0x05, 0x18, 0x01, // field 3: later scalar
            0x20, 0x07, 0x22, 0x00, // field 4: later empty bytes
            0x2A, 0x02, 0x08, 0x80, // field 5: truncated nested varint
            0x3A, 0x01, 0xFF, // field 7: invalid UTF-8
            0x42, 0x02, 0x08, 0x80, 0x42, 0x02, 0x08, 0x0B, // field 8: earlier malformed nested message
            0xFF, // outside the end of the slice
        ]
        let proto = try ProtoFields(storage.dropFirst().dropLast())
        #expect(proto.string(1) == "B")
        #expect(try proto.message(2)?.int32(1) == 9)
        #expect(try proto.messages(2).compactMap { $0.int32(1) } == [7, 9])
        #expect(proto.string(3) == nil)
        #expect(try proto.message(3) == nil)
        #expect(try proto.messages(3).compactMap { $0.int32(1) } == [5])
        #expect(proto.string(4) == "")
        let empty = try #require(try proto.message(4))
        #expect(!empty.has(1))
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            try proto.message(5)
        }
        #expect(proto.string(6) == nil)
        #expect(try proto.message(6) == nil)
        #expect(proto.string(7) == "\u{FFFD}")
        #expect(try proto.message(8)?.int32(1) == 11)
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
    func signedVarintListsPreserveMixedOrderAndRejectMalformedValues() throws {
        let negative: [UInt8] = Array(repeating: 0xFF, count: 9) + [0x01]
        let aboveInt32: [UInt8] = [0x80, 0x80, 0x80, 0x80, 0x08] // 2^31
        let bytes: [UInt8] = [0x08, 0x03, 0x0A, 0x0F] + negative + aboveInt32
            + [0x0A, 0x00, 0x08, 0x05]
        let proto = try ProtoFields(bytes)
        #expect(try proto.int32List(1) == [3, -1, Int32.min, 5])
        #expect(try proto.int64List(1) == [3, -1, 2_147_483_648, 5])
        #expect(try proto.int32List(2).isEmpty)
        #expect(try proto.int64List(2).isEmpty)

        let wrongWire = try ProtoFields(bytes + [0x0D, 0, 0, 0, 0])
        #expect(throws: KlibFormatError.corruptProto("field 1 is not a varint list")) {
            try wrongWire.int32List(1)
        }
        #expect(throws: KlibFormatError.corruptProto("field 1 is not a varint list")) {
            try wrongWire.int64List(1)
        }

        let malformed = try ProtoFields(bytes + [0x0A, 0x01, 0x80, 0x0D, 0, 0, 0, 0])
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            try malformed.int32List(1)
        }
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            try malformed.int64List(1)
        }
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
