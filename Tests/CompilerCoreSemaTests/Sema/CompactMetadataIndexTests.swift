#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CompactMetadataIndexTests {
    private func leanScan(_ data: Data) -> LeanParser.CompactMetadataIndexScan? {
        data.withUnsafeBytes { rawBytes in
            LeanParser.scanCompactMetadataIndex(rawBytes.bindMemory(to: UInt8.self))
        }
    }

    private func replaceUInt32(_ value: UInt32, at offset: Int, in data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { bytes in
            data.replaceSubrange(offset ..< offset + 4, with: bytes)
        }
    }

    @Test func leanScanReportsEmptySentinelAndExactBoundaries() throws {
        let data = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .property, mangledName: "_value", fqName: "demo.value", typeSignature: "I"),
            MetadataRecord(kind: .class, mangledName: "_box", fqName: "demo.Box"),
        ])
        let scan = try #require(leanScan(data))
        #expect(scan.recordCount == 2)
        #expect(scan.stringRanges.count == scan.stringCount)
        let sentinel = try #require(scan.stringRanges.first)
        #expect(sentinel.isEmpty)
        #expect(scan.stringRanges.last?.upperBound == scan.tableStart)
        #expect(scan.bodyStart == scan.tableStart + scan.recordCount * CompactMetadataIndex.entrySize)
        let file = try #require(IndexedMetadataFile(data: data))
        #expect(file.entries.count == 2)
    }

    @Test func leanScanRejectsStringCountMismatchAndTruncatedStringTable() throws {
        let data = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .property, mangledName: "_value", fqName: "demo.value", typeSignature: "I")
        ])
        let header = CompactMetadataIndex.magic.count
        let stringCount = data.withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 4, as: UInt32.self))
        }
        let stringBytes = data.withUnsafeBytes {
            Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 8, as: UInt32.self)))
        }
        for count in [stringCount - 1, stringCount + 1] {
            var mismatch = data
            replaceUInt32(count, at: header + 4, in: &mismatch)
            #expect(leanScan(mismatch) == nil)
            #expect(IndexedMetadataFile(data: mismatch) == nil)
        }
        let truncated = data.prefix(header + 16 + stringBytes - 1)
        #expect(leanScan(Data(truncated)) == nil)
        #expect(IndexedMetadataFile(data: truncated) == nil)
    }

    @Test func legacyV3GeneratedBytesRemainReadable() throws {
        func appendLegacy<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        let bodyLine = Data("class _box fq=demo.Box schema=v1\n".utf8)
        var strings = Data()
        appendLegacy(UInt32(0), to: &strings)
        appendLegacy(UInt32(8), to: &strings)
        strings.append(Data("demo.Box".utf8))
        appendLegacy(UInt32(4), to: &strings)
        strings.append(Data("_box".utf8))

        var data = CompactMetadataIndex.magic
        appendLegacy(UInt32(1), to: &data)
        appendLegacy(UInt32(3), to: &data)
        appendLegacy(UInt32(strings.count), to: &data)
        appendLegacy(UInt32(CompactMetadataIndex.entrySize), to: &data)
        data.append(strings)
        appendLegacy(UInt64(0), to: &data)
        appendLegacy(UInt64(bodyLine.count), to: &data)
        appendLegacy(UInt32(0), to: &data)
        appendLegacy(UInt32(1 << 15), to: &data)
        appendLegacy(UInt32(1), to: &data)
        appendLegacy(UInt32(0), to: &data)
        for id in [UInt32(1), 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] {
            appendLegacy(id, to: &data)
        }
        data.append(bodyLine)

        let scan = try #require(leanScan(data))
        #expect(scan.tableStart == CompactMetadataIndex.magic.count + 16 + strings.count)
        #expect(scan.bodyStart == scan.tableStart + CompactMetadataIndex.entrySize)
        let file = try #require(IndexedMetadataFile(data: data))
        let entry = try #require(file.entries.first)
        #expect(entry.compactRecord?.fqName == "demo.Box")
        #expect(entry.compactRecord?.mangledName == "_box")
        #expect(try #require(file.record(for: entry)).fqName == "demo.Box")
    }

    @Test(arguments: CompactMetadataIndex.kinds, CompactMetadataIndex.visibilities)
    func compactShellAndBodyMatchV2(kind: SymbolKind, visibility: Visibility) throws {
        let record = MetadataRecord(
            kind: kind, visibility: visibility, mangledName: "_KK_日本語", fqName: "demo.日本語",
            arity: 3, isSuspend: true, isInline: true, isOperator: true, isInfix: true,
            isOverride: true, isMemberExtension: true, receiverOwnerFQName: "demo.Owner",
            typeSignature: "F3<I,I,I,I>", valueParameterNames: ["a", "b", "c"],
            defaultStubExternalLinkName: "default_call", externalLinkName: "external_call",
            declaredFieldCount: 1, companionObjectFQName: "demo.Owner.Companion",
            objectInitializerLinkName: "object_init", companionInitializerLinkName: "companion_init",
            enumStaticInitLinkName: "enum_init", isDataClass: true, isOpenClass: true,
            isInnerClass: true, modality: .abstract, isSealedClass: true, isFunInterface: true,
            annotations: [MetadataAnnotationRecord(annotationFQName: "demo.Mark", arguments: ["日本語"])],
            isValueClass: true, isExpect: true, isActual: true,
            propertyReceiverTypeSignature: "Ldemo.Owner;", propertyGetterExternalLinkName: "getter",
            propertySetterExternalLinkName: "setter", propertySetterVisibility: .private, isMutable: true,
            nominalTypeParametersSignature: "Ldemo.Owner<O<T1>>;"
        )
        let encoder = MetadataEncoder()
        let v2 = try #require(IndexedMetadataFile(data: Data(encoder.serializeIndexed([record]).utf8)))
        let data = encoder.serializeCompactIndexed([record])
        let v3 = try #require(IndexedMetadataFile(data: data))
        let entry = try #require(v3.entries.first)
        #expect(entry.compactRecord != nil)
        #expect(encoder.serialize([entry.record]) == encoder.serialize([v2.entries[0].record]))
        #expect(entry.hasCompleteInitializerInfo == v2.entries[0].hasCompleteInitializerInfo)
        #expect(entry.record.typeSignature == nil)
        #expect(entry.record.annotations.isEmpty)
        #expect(encoder.serialize([try #require(v3.record(for: entry))]) == encoder.serialize([record]))
        #expect(encoder.serialize(MetadataDecoder().decode(data)) == encoder.serialize([record]))
        #expect(data == encoder.serializeCompactIndexed([record]))
    }

    @Test(arguments: CompactMetadataIndex.visibilities)
    func setterVisibilityIsAvailableBeforeBodyDecode(visibility: Visibility) throws {
        let record = MetadataRecord(
            kind: .property, mangledName: "_value", fqName: "demo.value",
            typeSignature: "I", propertySetterVisibility: visibility, isMutable: true
        )
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed([record])))
        let indexRecord = try #require(file.entries[0].compactRecord)
        #expect(indexRecord.propertySetterVisibility == visibility)
        #expect(indexRecord.record.propertySetterVisibility == visibility)
        let shell = try #require(DataFlowSemaPhase().makeImportedLibraryIndexRecord(
            indexRecord, path: "test", diagnostics: DiagnosticEngine(),
            interner: StringInterner(), nominalTypeParametersSignature: { _ in nil }
        ))
        #expect(shell.propertySetterVisibility == visibility)
        #expect(shell.typeSignature == nil)
    }

    @Test func innerClassFlagSurvivesEveryMetadataLayout() throws {
        let record = MetadataRecord(
            kind: .class, mangledName: "_inner", fqName: "demo.Outer.Inner", isInnerClass: true
        )
        let encoder = MetadataEncoder()
        for data in [Data(encoder.serialize([record]).utf8), Data(encoder.serializeIndexed([record]).utf8),
                     encoder.serializeCompactIndexed([record])] {
            let decoded = try #require(MetadataDecoder().decode(data).first)
            #expect(decoded.isInnerClass)
        }
    }

    @Test func inheritedConstructorVisibilitySurvivesEveryMetadataLayout() throws {
        let record = MetadataRecord(
            kind: .constructor, visibility: .protected,
            constructorVisibilityInherited: true,
            mangledName: "_nested_init", fqName: "demo.Owner.Nested.init"
        )
        let encoder = MetadataEncoder()
        let layouts = [
            Data(encoder.serialize([record]).utf8),
            Data(encoder.serializeIndexed([record]).utf8),
            encoder.serializeCompactIndexed([record]),
        ]
        for data in layouts {
            let decoded = try #require(MetadataDecoder().decode(data).first)
            #expect(decoded.constructorVisibilityInherited)
        }

        let file = try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed([record])))
        let indexRecord = try #require(file.entries.first?.compactRecord)
        #expect(indexRecord.constructorVisibilityInherited)
        let imported = try #require(DataFlowSemaPhase().makeImportedLibraryIndexRecord(
            indexRecord, path: "test", diagnostics: DiagnosticEngine(),
            interner: StringInterner(), nominalTypeParametersSignature: { _ in nil }
        ))
        #expect(imported.constructorVisibilityInherited)
    }

    @Test(arguments: [MetadataModality.final, .open, .abstract])
    func modalityAndMinimalDefaultsRoundTrip(modality: MetadataModality) throws {
        let record = MetadataRecord(kind: .class, fqName: "demo.C", modality: modality)
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed([record])))
        #expect(file.entries[0].record.modality == modality)
        #expect(file.entries[0].record.externalLinkName == nil)
        #expect(file.entries[0].record.visibility == .public)
        #expect(file.entries[0].record.arity == 0)
        #expect(file.entries[0].hasCompleteInitializerInfo)
    }

    @Test func emptyAndSlicedDataAreReadable() throws {
        let encoder = MetadataEncoder()
        #expect(try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed([]))).entries.isEmpty)
        let records = [MetadataRecord(kind: .property, fqName: "demo.日本語", typeSignature: "I")]
        var data = Data("padding".utf8)
        data.append(encoder.serializeCompactIndexed(records))
        let file = try #require(IndexedMetadataFile(data: data.dropFirst(7)))
        #expect(file.entries[0].fqName == "demo.日本語")
        #expect(try #require(file.record(for: file.entries[0])).typeSignature == "I")
    }

    @Test func unusedInvalidBodyRemainsLazy() throws {
        let records = [
            MetadataRecord(kind: .property, fqName: "demo.used", typeSignature: "I"),
            MetadataRecord(kind: .class, fqName: "demo.Unused"),
        ]
        var data = MetadataEncoder().serializeCompactIndexed(records)
        data[data.count - 2] = 0xFF
        let file = try #require(IndexedMetadataFile(data: data))
        #expect(try #require(file.record(for: file.entries[0])).typeSignature == "I")
        #expect(file.record(for: file.entries[1]) == nil)
        #expect(try #require(file.record(for: file.entries[0])).fqName == "demo.used")
    }

    @Test func rejectsTruncationAndMalformedTables() throws {
        let data = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_call", fqName: "demo.call", arity: 1)
        ])
        let header = CompactMetadataIndex.magic.count
        let stringBytes = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 8, as: UInt32.self))) }
        let table = header + 16 + stringBytes
        for end in 0 ..< data.count {
            #expect(IndexedMetadataFile(data: data.prefix(end)) == nil)
        }
        for (offset, value) in [
            (header, UInt32.max), (header + 4, UInt32.max), (header + 8, UInt32.max),
            (header + 12, UInt32(79)), (header + 16, UInt32.max),
            (table + 20, UInt32(1 << 21)), (table + 20, UInt32(1 << 22)),
            (table + 20, UInt32(5 << 18)), (table + 20, UInt32(3 << 16)),
            (table + 24, UInt32(16)), (table + 28, UInt32(4)),
            (table + 32, UInt32.max), (table + 32, UInt32(0)),
        ] {
            var corrupt = data
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { corrupt.replaceSubrange(offset ..< offset + 4, with: $0) }
            #expect(IndexedMetadataFile(data: corrupt) == nil)
        }
        for offset in [table, table + 8] {
            var corrupt = data
            corrupt.replaceSubrange(offset ..< offset + 8, with: repeatElement(UInt8(0xFF), count: 8))
            #expect(IndexedMetadataFile(data: corrupt) == nil)
        }
        var invalidUTF8 = data
        invalidUTF8[header + 16 + 8] = 0xFF
        #expect(IndexedMetadataFile(data: invalidUTF8) == nil)
    }

    @Test func parallelChunkDecodePreservesOrderAndRejectsCorruption() throws {
        let records = (0 ..< 5_000).map { index in
            MetadataRecord(
                kind: index.isMultiple(of: 7) ? .property : .function,
                visibility: CompactMetadataIndex.visibilities[index % 4],
                mangledName: "_m\(index)",
                fqName: "demo.pkg\(index % 5).f\(index)",
                arity: index.isMultiple(of: 7) ? 0 : index % 3,
                isInline: index.isMultiple(of: 7) ? false : index.isMultiple(of: 11),
                externalLinkName: index.isMultiple(of: 2) ? "link_\(index)" : nil
            )
        }
        let encoder = MetadataEncoder()
        let data = encoder.serializeCompactIndexed(records)
        let file = try #require(IndexedMetadataFile(data: data))
        #expect(file.entries.count == records.count)
        for (entry, record) in zip(file.entries, records) {
            let compact = try #require(entry.compactRecord)
            #expect(compact.fqName == record.fqName)
            #expect(compact.mangledName == record.mangledName)
            #expect(compact.kind == record.kind)
            #expect(compact.arity == record.arity)
            #expect(compact.isInline == record.isInline)
            #expect(compact.visibility == record.visibility)
            #expect(compact.externalLinkName == record.externalLinkName)
        }
        for index in [0, 1234, 4999] {
            let decoded = try #require(file.record(for: file.entries[index]))
            #expect(encoder.serialize([decoded]) == encoder.serialize([records[index]]))
        }

        let header = CompactMetadataIndex.magic.count
        let stringBytes = data.withUnsafeBytes {
            Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: header + 8, as: UInt32.self)))
        }
        let table = header + 16 + stringBytes
        var invalidUTF8 = data
        let stringOffset = try #require(data.range(of: Data("f1234".utf8)))
        invalidUTF8[stringOffset.lowerBound] = 0xFF
        #expect(IndexedMetadataFile(data: invalidUTF8) == nil)
        // Flags in the first and last table chunks (most-significant byte so
        // the reserved-bit check trips rather than setting boolean flags).
        for entryIndex in [0, 4999] {
            var corrupt = data
            corrupt[table + entryIndex * CompactMetadataIndex.entrySize + 23] = 0xFF
            #expect(IndexedMetadataFile(data: corrupt) == nil)
        }
        var badID = data
        withUnsafeBytes(of: UInt32.max.littleEndian) {
            badID.replaceSubrange(table + 2500 * CompactMetadataIndex.entrySize + 32 ..< table + 2500 * CompactMetadataIndex.entrySize + 36, with: $0)
        }
        #expect(IndexedMetadataFile(data: badID) == nil)
        var badOffset = data
        withUnsafeBytes(of: UInt64.max.littleEndian) {
            badOffset.replaceSubrange(table + 3000 * CompactMetadataIndex.entrySize ..< table + 3000 * CompactMetadataIndex.entrySize + 8, with: $0)
        }
        #expect(IndexedMetadataFile(data: badOffset) == nil)
        for end in [header + 16 + stringBytes / 2, table + 80, table + 3500 * 80 + 40, data.count - 10] {
            #expect(IndexedMetadataFile(data: data.prefix(end)) == nil)
        }
    }

    @Test func compactShellDoesNotReadSignaturesOrAllocateBodyRecords() throws {
        let record = MetadataRecord(
            kind: .function, mangledName: "_call", fqName: "demo.call", arity: 1, isInline: true,
            receiverOwnerFQName: "demo.Owner", typeSignature: "F1<I,I>",
            externalLinkName: "_call", isExpect: true
        )
        let file = try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexed([record])))
        let indexRecord = try #require(file.entries[0].compactRecord)
        let shell = try #require(DataFlowSemaPhase().makeImportedLibraryIndexRecord(
            indexRecord, path: "test", diagnostics: DiagnosticEngine(),
            interner: StringInterner(), nominalTypeParametersSignature: { _ in nil }
        ))
        #expect(shell.typeSignature == nil)
        #expect(shell.annotations.isEmpty)
        #expect(shell.isInline && shell.isExpect)
        #expect(shell.externalLinkName == "_call")
        #expect(shell.receiverOwnerFQName?.count == 2)
        #expect(MetadataEncoder.compactInlineKIRMangledNames(in: MetadataEncoder().serializeCompactIndexed([record])) == ["_call"])
    }
    @Test(arguments: ["duplicate", "arity", "malformed", "magic", "v1", "v2"])
    func invalidCompactImportsReportDiagnostics(problem: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let records = problem == "arity"
            ? [MetadataRecord(kind: .function, mangledName: "_call", fqName: "demo.call", arity: 1025)]
            : Array(repeating: MetadataRecord(
                kind: .class, mangledName: "_box", fqName: "demo.Box", nominalTypeParametersSignature: "C0"
            ), count: problem == "duplicate" ? 2 : 1)
        var data = MetadataEncoder().serializeCompactIndexed(records)
        if problem == "malformed" {
            data.removeLast()
        } else if problem == "magic" {
            data[0] = 0
        } else if problem == "v1" {
            data = Data(MetadataEncoder().serialize(records).utf8)
        } else if problem == "v2" {
            data = Data(MetadataEncoder().serializeIndexed(records).utf8)
        }
        try data.write(to: directory.appendingPathComponent("metadata.bin"))
        try "{\"formatVersion\":2,\"moduleName\":\"InvalidCompact\",\"metadata\":\"metadata.bin\"}"
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let context = makeCompilationContext(inputs: [], searchPaths: [directory.path], includeStdlib: false)
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: context.options, symbols: SymbolTable(), types: TypeSystem(),
            diagnostics: diagnostics, interner: context.interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0024" })
        #expect(work.importedBindings.isEmpty)
    }

}

extension CompactMetadataIndexTests {
    @Test func leanScanHandlesLargeStringTables() throws {
        let stringCount = 25_000
        let stringBytes = 4 * stringCount
        var data = CompactMetadataIndex.magic
        for value in [0, stringCount, stringBytes, CompactMetadataIndex.entrySize] {
            CompactMetadataIndex.append(UInt32(value), to: &data)
        }
        let stringsStart = data.count
        data.append(Data(repeating: 0, count: stringBytes))

        let result = data.withUnsafeBytes { raw in
            LeanParser.scanCompactMetadataIndex(raw.bindMemory(to: UInt8.self))
        }
        let scan = try #require(result)
        #expect(scan.stringCount == stringCount)
        #expect(scan.tableStart == data.count)
        #expect(scan.bodyStart == data.count)
        let emptyStringRanges = (1 ... stringCount).map { index in
            let offset = stringsStart + 4 * index
            return offset ..< offset
        }
        #expect(scan.stringRanges == emptyStringRanges)
    }
}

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
