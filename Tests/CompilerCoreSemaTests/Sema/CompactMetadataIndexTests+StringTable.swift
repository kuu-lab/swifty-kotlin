@testable import CompilerCore
import Foundation
import Testing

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
            let actual = CompactMetadataIndex.bodyLines(from: serialized)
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

    @Test func stringTableMatchesLegacyWithUnicodeAndMissingFields() {
        let decomposed = "cafe\u{301}"
        let composed = "caf\u{E9}"
        let long = String(repeating: "文🧪", count: 10_000)
        let records = [
            MetadataRecord(kind: .function, mangledName: decomposed, fqName: "demo.f",
                           receiverOwnerFQName: "", defaultStubExternalLinkName: "stub",
                           externalLinkName: composed, propertyReceiverTypeSignature: "ignored"),
            MetadataRecord(kind: .property, mangledName: "", fqName: "demo.p",
                           receiverOwnerFQName: "demo.f", defaultStubExternalLinkName: "ignored",
                           externalLinkName: "", propertyReceiverTypeSignature: "",
                           propertyGetterExternalLinkName: long),
            MetadataRecord(kind: .class, mangledName: composed, fqName: "demo.C",
                           companionObjectFQName: "demo.Companion", objectInitializerLinkName: "object.init",
                           companionInitializerLinkName: "", enumStaticInitLinkName: "enum.init",
                           propertyGetterExternalLinkName: "ignored", nominalTypeParametersSignature: "T"),
            MetadataRecord(kind: .field, mangledName: "demo.f", fqName: "demo.field",
                           propertyReceiverTypeSignature: "Receiver",
                           propertyGetterExternalLinkName: "a\u{0}b", nominalTypeParametersSignature: "ignored"),
        ]
        let fields: [[String?]] = [
            ["demo.f", decomposed, nil, "stub", composed, nil, nil, nil, nil, nil, nil, nil],
            ["demo.p", "", "demo.f", nil, nil, "", long, nil, nil, nil, nil, nil],
            ["demo.C", composed, nil, nil, nil, nil, nil, "T", "demo.Companion", "object.init", nil, "enum.init"],
            ["demo.field", "demo.f", nil, nil, nil, "Receiver", "a\u{0}b", nil, nil, nil, nil, nil],
        ]
        expectLegacyStringTable(records, fields: fields)
    }

    @Test func stringTableMatchesLegacyAcrossManyEntries() {
        let records = (0 ..< 5_000).map { index in
            MetadataRecord(kind: .function, mangledName: "shared\(index % 257)", fqName: "demo.項目\(index)")
        }
        let fields: [[String?]] = records.map { record in
            [record.fqName, record.mangledName] + Array(repeating: nil, count: 10)
        }
        expectLegacyStringTable(records, fields: fields)
        expectLegacyStringTable([], fields: [])
    }

    private func expectLegacyStringTable(_ records: [MetadataRecord], fields: [[String?]]) {
        var ids = ["": UInt32(0)]
        var table = Data(repeating: 0, count: 4)
        func intern(_ value: String?) -> UInt32 {
            guard let value else { return 0 }
            if let id = ids[value] { return id }
            let id = UInt32(ids.count)
            ids[value] = id
            var length = UInt32(value.utf8.count).littleEndian
            withUnsafeBytes(of: &length) { table.append(contentsOf: $0) }
            table.append(contentsOf: value.utf8)
            return id
        }
        let expectedIndices = fields.map { $0.map(intern) }

        let data = MetadataEncoder().serializeCompactIndexed(records)
        let header = CompactMetadataIndex.magic.count
        let tableStart = header + 16
        data.withUnsafeBytes { raw in
            func readIndex(_ offset: Int) -> UInt32 {
                UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }
            #expect(readIndex(header) == records.count)
            #expect(readIndex(header + 4) == ids.count)
            #expect(readIndex(header + 8) == table.count)
            let recordsStart = tableStart + Int(readIndex(header + 8))
            guard recordsStart + records.count * CompactMetadataIndex.entrySize <= data.count else {
                Issue.record("Compact table or records extend beyond the encoded output")
                return
            }
            #expect(data[tableStart ..< recordsStart] == table)
            let indices = records.indices.map { row in
                let rowStart = recordsStart + row * CompactMetadataIndex.entrySize
                return (0 ..< 12).map { readIndex(rowStart + 32 + $0 * 4) }
            }
            #expect(indices == expectedIndices)
        }
    }
}
