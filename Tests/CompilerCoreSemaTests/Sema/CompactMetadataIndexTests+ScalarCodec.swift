#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension CompactMetadataIndexTests {
    private struct SingleRowTransportProbe: LeanWordRequest {
        static let key: UInt64 = 42
        static let inputWidth = 2
        static let outputWidth = 1
        let mode: UInt64
        let payload: UInt64

        func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
            words[start] = mode
            words[start + 1] = payload
        }

        static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> UInt64? {
            #expect(start == 0)
            #expect(words.count == outputWidth)
            let value = words[start]
            if value == UInt64.max - 1 {
                Issue.record("Rejected output must not be decoded")
                return nil
            }
            return value == UInt64.max ? nil : value
        }
    }

    @Test
    func singleRowTransportPreservesBufferLayoutAndRejectsBeforeDecoding() throws {
        let transport = LeanWordTransport(invoke: { input, count, output, capacity in
            guard let input, let output, count == 3, capacity == 1, input[0] == 42 else {
                return UInt64.max
            }
            switch input[1] {
            case 0:
                output[0] = input[2]
                return 1
            case 1:
                output[0] = UInt64.max
                return 1
            default:
                output[0] = UInt64.max - 1
                return input[1] == 2 ? 0 : UInt64.max
            }
        })
        #expect(try transport.call(SingleRowTransportProbe(mode: 0, payload: 0x12345678)) == 0x12345678)
        for mode in UInt64(1) ... UInt64(3) {
            #expect(throws: LeanWordError.self) {
                _ = try transport.call(SingleRowTransportProbe(mode: mode, payload: 0))
            }
        }
    }

    private func checkScalar<T: FixedWidthInteger>(
        _ value: T,
        bytes: [UInt8],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        let prefix: [UInt8] = [0x5A, 0xA5, 0x5A]
        var encoded = Data(prefix)
        CompactMetadataIndex.append(value, to: &encoded)
        #expect(encoded == Data(prefix + bytes), sourceLocation: sourceLocation)

        var legacy = value.littleEndian
        let legacyBytes = withUnsafeBytes(of: &legacy) { Data($0) }
        #expect(Data(bytes) == legacyBytes, sourceLocation: sourceLocation)
        encoded.withUnsafeBytes { raw in
            let decoded = CompactIndexScalarCodec.integer(T.self, from: raw, at: 3)
            let legacyDecoded = T(littleEndian: raw.loadUnaligned(fromByteOffset: 3, as: T.self))
            #expect(decoded == value, sourceLocation: sourceLocation)
            #expect(decoded == legacyDecoded, sourceLocation: sourceLocation)
        }
    }

    private func checkScalarBoundaries<Unsigned: FixedWidthInteger & UnsignedInteger, Signed: FixedWidthInteger & SignedInteger>(
        _ unsigned: Unsigned.Type, _ signed: Signed.Type, width: Int
    ) {
        let zeros = [UInt8](repeating: 0, count: width)
        let ones = [UInt8](repeating: 0xFF, count: width)
        checkScalar(Unsigned.min, bytes: zeros)
        checkScalar(Unsigned.max, bytes: ones)
        checkScalar(Signed.min, bytes: Array(zeros.dropLast()) + [0x80])
        checkScalar(Signed.max, bytes: Array(ones.dropLast()) + [0x7F])
        checkScalar(Signed(-1), bytes: ones)
        checkScalar(Signed(-2), bytes: [0xFE] + ones.dropFirst())
    }

    @Test func parallelChunkRangesStayBoundedAtTheTail() {
        let small = CompactMetadataIndex.DecodeChunkPlan(itemCount: 10, chunkCount: 3)
        #expect(small.range(at: 0) == 0 ..< 4)
        #expect(small.range(at: 1) == 4 ..< 8)
        #expect(small.range(at: 2) == 8 ..< 10)

        // The original 512-processor formula chooses 2048 workers here.
        let count = 2_097_153
        let plan = CompactMetadataIndex.DecodeChunkPlan(itemCount: count, chunkCount: 2048)
        #expect(plan.range(at: 2046) == 2_097_150 ..< count)
        #expect(plan.range(at: 2047) == count ..< count)
        var previousEnd = 0
        for index in 0 ..< 2048 {
            let range = plan.range(at: index)
            #expect(range.lowerBound == previousEnd)
            #expect(range.upperBound <= count)
            previousEnd = range.upperBound
        }
        #expect(previousEnd == count)

        let extreme = CompactMetadataIndex.DecodeChunkPlan(itemCount: Int.max, chunkCount: 2)
        let half = Int.max / 2 + 1
        #expect(extreme.range(at: 0) == 0 ..< half)
        #expect(extreme.range(at: 1) == half ..< Int.max)
        #expect(extreme.range(at: Int.max) == Int.max ..< Int.max)
        #expect(CompactMetadataIndex.DecodeChunkPlan(itemCount: 0, chunkCount: 1).range(at: 0).isEmpty)
    }

    @Test func scalarCodecKnownBytes() {
        checkScalar(Int16(-2), bytes: [0xFE, 0xFF])
    }

    @available(macOS 15.0, *)
    @Test func scalarCodecWideIntegerKnownBytes() {
        checkScalarBoundaries(UInt128.self, Int128.self, width: 16)
        checkScalar(
            UInt128(0x0123456789ABCDEFFEDCBA9876543210),
            bytes: [0x10, 0x32, 0x54, 0x76, 0x98, 0xBA, 0xDC, 0xFE, 0xEF, 0xCD, 0xAB, 0x89, 0x67, 0x45, 0x23, 0x01]
        )
    }
}

extension CompactMetadataIndexTests {
    @Test func compactBodyAssemblyPreservesLegacySplittingAndByteRanges() {
        let cases = [
            ["symbols=0"],
            ["symbols=4", "", "A\r", "\nB", "C\r\nD"],
            ["symbols=3", "cafe\u{301}", "🇯🇵\t文", "X\u{0085}Y\u{2028}Z\u{2029}W"],
            ["symbols=2", "a\u{0000}b", "X\u{000B}Y\u{000C}Z"],
        ]
        for serialized in cases {
            let expected = (serialized.joined(separator: "\n") + "\n")
                .split(whereSeparator: \.isNewline).dropFirst()
            var actual: [Substring] = []
            for line in serialized.dropFirst() {
                CompactMetadataIndex.forEachBodyFragment(in: line) { actual.append($0) }
            }
            #expect(actual.map { Array($0.utf8) } == expected.map { Array($0.utf8) })
            var body = Data()
            var expectedBody = Data()
            for (row, line) in zip(actual, expected) {
                let bytes = Data((line + "\n").utf8)
                let range = CompactMetadataIndex.appendBodyLine(row, to: &body)
                #expect(range.offset == expectedBody.count)
                #expect(range.length == bytes.count)
                expectedBody.append(bytes)
            }
            #expect(body == expectedBody)
        }
    }

    @Test func compactBodyAndWireOffsetsStillMatchLegacySerialization() {
        let records = [
            MetadataRecord(kind: .function, mangledName: "demo_f", fqName: "demo.f"),
            MetadataRecord(kind: .property, mangledName: "cafe\u{301}", fqName: "demo.文"),
            MetadataRecord(kind: .field, mangledName: "demo_value", fqName: "demo.value",
                           propertyGetterExternalLinkName: "a\u{0}b"),
        ]
        let encoder = MetadataEncoder()
        let data = encoder.serializeCompactIndexed(records)
        let header = CompactMetadataIndex.magic.count
        var expectedBody = Data()
        let expectedRanges = encoder.serialize(records).split(whereSeparator: \.isNewline)
            .dropFirst().map { line in
                let bytes = Data((line + "\n").utf8)
                let range = (offset: expectedBody.count, length: bytes.count)
                expectedBody.append(bytes)
                return range
            }
        data.withUnsafeBytes { raw in
            let stringTableBytes = Int(UInt32(littleEndian: raw.loadUnaligned(
                fromByteOffset: header + 8, as: UInt32.self
            )))
            let recordsStart = header + 16 + stringTableBytes
            let expectedBodyStart = recordsStart + records.count * CompactMetadataIndex.entrySize
            #expect(Data(data[expectedBodyStart...]) == expectedBody)
            for (row, expected) in expectedRanges.enumerated() {
                let start = recordsStart + row * CompactMetadataIndex.entrySize
                let offset = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: start, as: UInt64.self))
                let length = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: start + 8, as: UInt64.self))
                #expect(offset == UInt64(expected.offset))
                #expect(length == UInt64(expected.length))
            }
        }
    }

    @Test func compactBodyRetainsGlobalZipWithEmbeddedNewlineFragments() throws {
        let duplicate = MetadataRecord(kind: .property, mangledName: "same", fqName: "demo.same")
        let records = [
            MetadataRecord(kind: .function, mangledName: "first\r\nextra\u{2028}fragment",
                           fqName: "demo.cafe\u{301}"),
            duplicate, duplicate,
            MetadataRecord(kind: .class, mangledName: "café", fqName: "demo.文"),
        ]
        let encoder = MetadataEncoder()
        let allFragments = encoder.serialize(records).split(whereSeparator: \.isNewline).dropFirst()
        #expect(allFragments.count > records.count)
        let expected = allFragments.prefix(records.count)
        let data = encoder.serializeCompactIndexed(records)
        let decoded = try #require(IndexedMetadataFile(data: data))
        #expect(decoded.entries.count == records.count)
        #expect(decoded.entries.map { $0.compactRecord.fqName } == records.map(\.fqName))
        var expectedBody = Data()
        let ranges = expected.map { fragment in
            CompactMetadataIndex.appendBodyLine(fragment, to: &expectedBody)
        }
        let header = CompactMetadataIndex.magic.count
        let stringTableBytes = data.withUnsafeBytes {
            Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 8, as: UInt32.self)))
        }
        let bodyStart = header + 16 + stringTableBytes + records.count * CompactMetadataIndex.entrySize
        #expect(Data(data[bodyStart...]) == expectedBody)
        #expect(decoded.entries.map(\.offset) == ranges.map(\.offset))
        #expect(decoded.entries.map(\.length) == ranges.map(\.length))
    }

}
#endif
