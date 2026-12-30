@testable import CompilerCore
import Foundation
import Testing

#if canImport(Testing)
@testable import CompilerTestSupport

@Suite
struct CompactMetadataIndexTests {

    @Test
    func compactAssemblyCapacityIsExactAndBounded() {
        let limit = MetadataEncoder.compactAssemblyReservationLimit
        #expect(MetadataEncoder.compactAssemblyCapacity([34, 0, 0, 0]) == 34)
        #expect(MetadataEncoder.compactAssemblyCapacity([34, 9_663_159, 4_496_560, 19_897_587]) == 34_057_340)
        #expect(MetadataEncoder.compactAssemblyCapacity([limit - 1, 1]) == limit)
        #expect(MetadataEncoder.compactAssemblyCapacity([limit, 1]) == nil)
        #expect(MetadataEncoder.compactAssemblyCapacity([Int.max, Int.max]) == nil)
        #expect(MetadataEncoder.compactAssemblyCapacity([1, -1]) == nil)
    }

    @Test(arguments: ["\n", "\r\n"])
    func retiredExplicitV2MetadataDoesNotFallBackToV1(newline: String) throws {
        let record = MetadataRecord(
            kind: .function, mangledName: "_demo_test", fqName: "demo.日本語",
            typeSignature: "F0<I>"
        )
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let v1 = encoder.serialize([record])
        let body = v1.split(whereSeparator: \.isNewline).dropFirst()
            .joined(separator: newline) + newline
        let retiredHeaders = [
            ["kklib-metadata-v2", "records=1", "body"],
            ["kklib-metadata-v2", "records=invalid", "index", "body"],
            ["kklib-metadata-v2", "records=1", "index", "body"],
            ["kklib-metadata-v2", "records=0", "index", "0\t\(body.utf8.count)\tfunction _demo_test fq=demo.日本語 schema=v1", "body"],
            ["kklib-metadata-v2", "records=2", "index", "0\t\(body.utf8.count)\tfunction _demo_test fq=demo.日本語 schema=v1", "body"],
            ["kklib-metadata-v2", "records=1", "index", "truncated", "body"],
            ["kklib-metadata-v2", "records=1", "index", "-1\t5\tfunction _demo_test fq=demo.日本語 schema=v1", "body"],
            ["kklib-metadata-v2", "records=1", "index", "0\t\(body.utf8.count)\tfunction _demo_test fq=demo.日本語 schema=v1", "body"],
        ]
        for header in retiredHeaders {
            let malformed = header.joined(separator: newline) + newline + body
            let bytes = Data(malformed.utf8)
            #expect(IndexedMetadataFile(data: bytes) == nil)
            #expect(decoder.decode(malformed).isEmpty)
            #expect(decoder.decode(bytes).isEmpty)
        }

        let emptyV2 = ["kklib-metadata-v2", "records=0", "index", "body", ""].joined(separator: newline)
        #expect(IndexedMetadataFile(data: Data(emptyV2.utf8)) == nil)
        #expect(decoder.decode(emptyV2).isEmpty)
        #expect(decoder.decode(Data(emptyV2.utf8)).isEmpty)
        // Raw record-body grammar remains supported; only the retired outer text index is rejected.
        #expect(decoder.decode(v1).map(\.fqName) == [record.fqName])
        #expect(decoder.decode(encoder.serializeCompactIndexed([record])).map(\.fqName) == [record.fqName])
    }

    @Test(arguments: [false, true])
    func indexedRecordCacheDistinguishesLengthsAtSameOffset(reverse: Bool) throws {
        let incomplete = "function _same"
        let short = incomplete + " fq=demo.same schema=v1 arity=1"
        let long = short + " arity=2"
        let shell = MetadataRecord(kind: .function, mangledName: "_same", fqName: "demo.same")
        let data = MetadataEncoder().serializeCompactIndexedFixture([shell], recordBodies: [Data(long.utf8)])
        let file = try #require(IndexedMetadataFile(data: data))
        let compactRecord = try #require(file.entries.first).compactRecord
        let lengths = [short.utf8.count, long.utf8.count, incomplete.utf8.count, short.utf8.count]
        // Keep identical offsets with differing extents over one real compact body.
        let entries = lengths.map { MetadataIndexEntry(offset: 0, length: $0, compactRecord: compactRecord) }
        let order = reverse ? [1, 0, 2, 3] : [0, 1, 2, 3]
        let expected: [Int?] = [1, 2, nil, 1]
        for i in order {
            #expect(file.record(for: entries[i])?.arity == expected[i])
        }
        for i in order.reversed() {
            #expect(file.record(for: entries[i])?.arity == expected[i])
        }
    }

    @Test(arguments: CompactMetadataIndex.kinds, CompactMetadataIndex.visibilities)
    func compactShellAndBodyPreserveExpectedFields(kind: SymbolKind, visibility: Visibility) throws {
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
        let callable = kind == .function || kind == .constructor
        let property = kind == .property || kind == .field
        let nominal = [SymbolKind.class, .interface, .object, .enumClass, .annotationClass].contains(kind)
        let expectedShell = MetadataRecord(
            kind: kind, visibility: visibility, mangledName: "_KK_日本語", fqName: "demo.日本語",
            arity: callable ? 3 : 0, isSuspend: callable, isInline: callable, isOperator: callable,
            isInfix: callable, isOverride: callable, isMemberExtension: true, receiverOwnerFQName: "demo.Owner",
            defaultStubExternalLinkName: callable ? "default_call" : nil, externalLinkName: "external_call",
            companionObjectFQName: nominal ? "demo.Owner.Companion" : nil,
            objectInitializerLinkName: nominal ? "object_init" : nil,
            companionInitializerLinkName: nominal ? "companion_init" : nil,
            enumStaticInitLinkName: nominal ? "enum_init" : nil, isDataClass: true, isOpenClass: true,
            isInnerClass: true, modality: .abstract, isSealedClass: true, isFunInterface: true,
            isValueClass: true, isExpect: true, isActual: true,
            propertyReceiverTypeSignature: property ? "Ldemo.Owner;" : nil,
            propertyGetterExternalLinkName: property ? "getter" : nil,
            propertySetterVisibility: property ? .private : nil, isMutable: property,
            nominalTypeParametersSignature: nominal ? "Ldemo.Owner<O<T1>>;" : nil
        )
        let data = encoder.serializeCompactIndexed([record])
        let v3 = try #require(IndexedMetadataFile(data: data))
        let entry = try #require(v3.entries.first)
        #expect(encoder.serialize([entry.record]) == encoder.serialize([expectedShell]))
        #expect(entry.record.mangledName == expectedShell.mangledName)
        #expect(entry.record.visibility == visibility)
        #expect(entry.record.receiverOwnerFQName == record.receiverOwnerFQName)
        #expect(entry.hasCompleteInitializerInfo == nominal)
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
        let indexRecord = file.entries[0].compactRecord
        #expect(indexRecord.propertySetterVisibility == visibility)
        #expect(indexRecord.record.propertySetterVisibility == visibility)
        let shell = try #require(DataFlowSemaPhase().makeImportedLibraryIndexRecord(
            indexRecord, path: "test", diagnostics: DiagnosticEngine(),
            interner: StringInterner(), nominalTypeParametersSignature: { _ in nil }
        ))
        #expect(shell.propertySetterVisibility == visibility)
        #expect(shell.typeSignature == nil)
    }

    @Test func innerClassFlagSurvivesRawBodyAndCompactMetadata() throws {
        let record = MetadataRecord(
            kind: .class, mangledName: "_inner", fqName: "demo.Outer.Inner", isInnerClass: true
        )
        let encoder = MetadataEncoder()
        for data in [Data(encoder.serialize([record]).utf8), encoder.serializeCompactIndexed([record])] {
            let decoded = try #require(MetadataDecoder().decode(data).first)
            #expect(decoded.isInnerClass)
        }
    }

    @Test func inheritedConstructorVisibilitySurvivesRawBodyAndCompactMetadata() throws {
        let record = MetadataRecord(
            kind: .constructor, visibility: .protected,
            constructorVisibilityInherited: true,
            mangledName: "_nested_init", fqName: "demo.Owner.Nested.init"
        )
        let encoder = MetadataEncoder()
        let layouts = [
            Data(encoder.serialize([record]).utf8),
            encoder.serializeCompactIndexed([record]),
        ]
        for data in layouts {
            let decoded = try #require(MetadataDecoder().decode(data).first)
            #expect(decoded.constructorVisibilityInherited)
        }

        let file = try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed([record])))
        let indexRecord = try #require(file.entries.first).compactRecord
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
            let compact = entry.compactRecord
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
        // Flags across the table and word-batch boundaries (most-significant
        // byte so the reserved-bit check trips rather than setting booleans).
        for entryIndex in [0, 1023, 1024, 1025, 2047, 2048, 4999] {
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
        let indexRecord = file.entries[0].compactRecord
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
            // A syntactically valid retired outer index must still be rejected.
            let body = "class _box fq=demo.Box schema=v1 typeParamsSig=C0\n"
            data = Data("kklib-metadata-v2\nrecords=1\nindex\n0\t\(body.utf8.count)\tclass _box fq=demo.Box schema=v1 typeParamsSig=C0\nbody\n\(body)".utf8)
        }
        try data.write(to: directory.appendingPathComponent("metadata.bin"))
        try "{\"formatVersion\":2,\"sourceVarargStorageABI\":\"array-v1\",\"moduleName\":\"InvalidCompact\",\"metadata\":\"metadata.bin\"}"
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
#endif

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
                           companionInitializerLinkName: "companion.init", enumStaticInitLinkName: "enum.init",
                           propertyGetterExternalLinkName: "ignored", nominalTypeParametersSignature: "T"),
            MetadataRecord(kind: .field, mangledName: "demo.f", fqName: "demo.field",
                           propertyReceiverTypeSignature: "Receiver",
                           propertyGetterExternalLinkName: "a\u{0}b", nominalTypeParametersSignature: "ignored"),
        ]
        let fields: [[String?]] = [
            ["demo.f", decomposed, nil, "stub", composed, nil, nil, nil, nil, nil, nil, nil],
            ["demo.p", "", "demo.f", nil, nil, "", long, nil, nil, nil, nil, nil],
            ["demo.C", composed, nil, nil, nil, nil, nil, "T", "demo.Companion", "object.init", "companion.init", "enum.init"],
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
