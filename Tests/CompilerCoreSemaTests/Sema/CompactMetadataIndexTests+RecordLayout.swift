#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension CompactMetadataIndexTests {
    @Test func compactRecordEnumCodesMatchV3() throws {
        let kinds: [SymbolKind] = [
            .package, .class, .interface, .object, .enumClass, .annotationClass,
            .typeAlias, .function, .constructor, .property, .field, .backingField,
            .typeParameter, .valueParameter, .local, .label,
        ]
        let visibilities: [Visibility] = [.public, .private, .internal, .protected]
        let records = kinds.flatMap { kind in
            visibilities.map { MetadataRecord(kind: kind, visibility: $0, fqName: "demo.record") }
        }
        let data = MetadataEncoder().serializeCompactIndexed(records)
        let scan = try #require(data.withUnsafeBytes {
            LeanParser.scanCompactMetadataIndex($0.bindMemory(to: UInt8.self))
        })
        let file = try #require(IndexedMetadataFile(data: data))
        try #require(file.entries.count == records.count)
        for (index, record) in records.enumerated() {
            let kind = try #require(kinds.firstIndex(of: record.kind))
            let visibility = try #require(visibilities.firstIndex(of: record.visibility))
            let offset = scan.tableStart + index * 80
            #expect(Array(data[offset + 24 ..< offset + 32]) == [UInt8(kind), 0, 0, 0, UInt8(visibility), 0, 0, 0])
            #expect(file.entries[index].compactRecord?.kind == record.kind)
            #expect(file.entries[index].compactRecord?.visibility == record.visibility)
        }
    }

    @Test func compactRecordLayoutMatchesLegacyAcrossBatches() throws {
        let fixtures: [MetadataRecord] = [
            MetadataRecord(
                kind: .function, visibility: .private, mangledName: "call", fqName: "demo.call",
                arity: 257, isSuspend: true, isInline: true, isMemberExtension: true,
                receiverOwnerFQName: "demo.Owner", defaultStubExternalLinkName: "stub", externalLinkName: "link"
            ),
            MetadataRecord(
                kind: .property, visibility: .internal, fqName: "demo.value", typeSignature: "I",
                propertyReceiverTypeSignature: "I", propertyGetterExternalLinkName: "getter",
                propertySetterVisibility: .protected, isMutable: true
            ),
            MetadataRecord(
                kind: .class, visibility: .protected, mangledName: "box", fqName: "demo.Box",
                companionObjectFQName: "demo.Box.Companion", objectInitializerLinkName: "object_init",
                companionInitializerLinkName: "companion_init", enumStaticInitLinkName: "enum_init",
                nominalTypeParametersSignature: "C0"
            ),
            MetadataRecord(
                kind: .constructor, constructorVisibilityInherited: true, fqName: "demo.Box.init",
                receiverOwnerFQName: "", defaultStubExternalLinkName: "", externalLinkName: ""
            ),
        ]
        let legacyFields: [[UInt32]] = [
            [257, 0x23, 7, 1, 1, 2, 3, 4, 5, 0, 0, 0, 0, 0, 0, 0],
            [0, 0x100040, 9, 2, 6, 0, 0, 0, 0, 7, 8, 0, 0, 0, 0, 0],
            [0, 0x8000, 1, 3, 9, 10, 0, 0, 0, 0, 0, 11, 12, 13, 14, 15],
            [0, 0x200000, 8, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ]
        let records = (0 ..< 4_096).map { fixtures[$0 % fixtures.count] }
        let encoder = MetadataEncoder()
        let data = encoder.serializeCompactIndexed(records)
        let scan = try #require(data.withUnsafeBytes {
            LeanParser.scanCompactMetadataIndex($0.bindMemory(to: UInt8.self))
        })
        let file = try #require(IndexedMetadataFile(data: data))
        let lines = encoder.serialize(records).split { $0.isNewline }.dropFirst()

        try #require(file.entries.count == records.count)
        try #require(lines.count == records.count)

        var legacy = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { legacy.append(contentsOf: $0) }
        }
        var offset: UInt64 = 0
        for (index, line) in lines.enumerated() {
            let length = UInt64(line.utf8.count + 1)
            append(offset)
            append(length)
            for field in legacyFields[index % legacyFields.count] {
                append(field)
            }
            #expect(file.entries[index].offset == Int(offset))
            #expect(file.entries[index].length == Int(length))
            offset += length
        }

        #expect(scan.bodyStart == scan.tableStart + records.count * 80)
        #expect(UInt64(data.count - scan.bodyStart) == offset)
        #expect(data[scan.tableStart ..< scan.bodyStart] == legacy)
        for index in [0, 1, 2, 3, 1_023, 1_024, 2_047, 2_048, 4_095] {
            let row = try #require(file.entries[index].compactRecord)
            let source = records[index]
            #expect(row.kind == source.kind)
            #expect(row.visibility == source.visibility)
            #expect(row.propertySetterVisibility == source.propertySetterVisibility)
            #expect(row.receiverOwnerFQName == (source.receiverOwnerFQName == "" ? nil : source.receiverOwnerFQName))
            #expect(row.defaultStubExternalLinkName == (source.defaultStubExternalLinkName == "" ? nil : source.defaultStubExternalLinkName))
            #expect(row.externalLinkName == (source.externalLinkName == "" ? nil : source.externalLinkName))
            #expect(row.propertyReceiverTypeSignature == source.propertyReceiverTypeSignature)
            #expect(row.propertyGetterExternalLinkName == source.propertyGetterExternalLinkName)
            #expect(row.nominalTypeParametersSignature == source.nominalTypeParametersSignature)
            #expect(row.companionObjectFQName == source.companionObjectFQName)
            #expect(row.objectInitializerLinkName == source.objectInitializerLinkName)
            #expect(row.companionInitializerLinkName == source.companionInitializerLinkName)
            #expect(row.enumStaticInitLinkName == source.enumStaticInitLinkName)
        }

        for (index, field, badByte) in [(1_023, 24, UInt8(16)), (1_024, 28, UInt8(4)), (4_095, 76, UInt8.max)] {
            var corrupt = data
            corrupt[scan.tableStart + index * 80 + field] = badByte
            #expect(IndexedMetadataFile(data: corrupt) == nil)
        }
    }
}
#endif
