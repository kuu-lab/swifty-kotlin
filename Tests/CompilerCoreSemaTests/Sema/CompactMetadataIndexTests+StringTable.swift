@testable import CompilerCore
import Foundation
import Testing

extension CompactMetadataIndexTests {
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
