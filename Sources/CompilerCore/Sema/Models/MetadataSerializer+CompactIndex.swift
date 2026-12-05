import Foundation

struct CompactMetadataIndexRecord {
    let kind: SymbolKind
    let visibility: Visibility
    let arity: Int
    let flags: UInt32
    let propertySetterVisibility: Visibility?
    let fqName: String
    let mangledName: String
    let receiverOwnerFQName: String?
    let defaultStubExternalLinkName: String?
    let externalLinkName: String?
    let propertyReceiverTypeSignature: String?
    let propertyGetterExternalLinkName: String?
    let nominalTypeParametersSignature: String?
    let companionObjectFQName: String?
    let objectInitializerLinkName: String?
    let companionInitializerLinkName: String?
    let enumStaticInitLinkName: String?
    var isSuspend: Bool { flags & (1 << 0) != 0 }
    var isInline: Bool { flags & (1 << 1) != 0 }
    var isOperator: Bool { flags & (1 << 2) != 0 }
    var isInfix: Bool { flags & (1 << 3) != 0 }
    var isOverride: Bool { flags & (1 << 4) != 0 }
    var isMemberExtension: Bool { flags & (1 << 5) != 0 }
    var constructorVisibilityInherited: Bool { flags & (1 << 21) != 0 }
    var isMutable: Bool { flags & (1 << 6) != 0 }
    var isDataClass: Bool { flags & (1 << 7) != 0 }
    var isOpenClass: Bool { flags & (1 << 8) != 0 }
    var isInnerClass: Bool { flags & (1 << 9) != 0 }
    var isSealedClass: Bool { flags & (1 << 10) != 0 }
    var isFunInterface: Bool { flags & (1 << 11) != 0 }
    var isValueClass: Bool { flags & (1 << 12) != 0 }
    var isExpect: Bool { flags & (1 << 13) != 0 }
    var isActual: Bool { flags & (1 << 14) != 0 }
    var hasCompleteInitializerInfo: Bool { flags & (1 << 15) != 0 }
    var modality: MetadataModality {
        switch (flags >> 16) & 3 {
        case 1: .open
        case 2: .abstract
        default: .final
        }
    }

    var record: MetadataRecord {
        MetadataRecord(
            kind: kind, visibility: visibility,
            constructorVisibilityInherited: constructorVisibilityInherited,
            mangledName: mangledName, fqName: fqName,
            arity: arity,
            isSuspend: isSuspend,
            isInline: isInline,
            isOperator: isOperator,
            isInfix: isInfix,
            isOverride: isOverride,
            isMemberExtension: isMemberExtension,
            receiverOwnerFQName: receiverOwnerFQName,
            defaultStubExternalLinkName: defaultStubExternalLinkName,
            externalLinkName: externalLinkName,
            companionObjectFQName: companionObjectFQName,
            objectInitializerLinkName: objectInitializerLinkName,
            companionInitializerLinkName: companionInitializerLinkName,
            enumStaticInitLinkName: enumStaticInitLinkName,
            isDataClass: isDataClass,
            isOpenClass: isOpenClass,
            isInnerClass: isInnerClass,
            modality: modality,
            isSealedClass: isSealedClass,
            isFunInterface: isFunInterface,
            isValueClass: isValueClass,
            isExpect: isExpect,
            isActual: isActual,
            propertyReceiverTypeSignature: propertyReceiverTypeSignature,
            propertyGetterExternalLinkName: propertyGetterExternalLinkName,
            propertySetterVisibility: propertySetterVisibility,
            isMutable: isMutable,
            nominalTypeParametersSignature: nominalTypeParametersSignature
        )
    }
}

/// v3 uses little-endian integers, a shared UTF-8 string table, and 80-byte
/// entries. IDs are explicit wire values, independent of Swift enum raw values.
enum CompactMetadataIndex {
    static let magic = Data("kklib-metadata-v3\n".utf8)
    static let entrySize = CompactMetadataRecordEncodeInput.outputWidth * MemoryLayout<UInt64>.size
    // These alphabetical tags identify Swift cases at the Lean ABI boundary.
    static let kinds: [SymbolKind] = [
        .annotationClass, .backingField, .class, .constructor, .enumClass, .field, .function,
        .interface, .label, .local, .object, .package, .property, .typeAlias, .typeParameter, .valueParameter,
    ]
    static let visibilities: [Visibility] = [.internal, .private, .protected, .public]

    static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    static let recordBatchSize = 1024
    private static let parallelChunkSize = 1024

    static func appendRecords(_ requests: [CompactMetadataRecordEncodeInput], to table: inout Data) {
        guard !requests.isEmpty else { return }
        guard let records = LeanParser.runWordBatch(requests) else {
            preconditionFailure("Lean compact metadata record encoder unavailable")
        }
        var words: [UInt64] = []
        words.reserveCapacity(records.count * CompactMetadataRecordEncodeInput.outputWidth)
        for record in records {
            words.append(record.word0.littleEndian)
            words.append(record.word1.littleEndian)
            words.append(record.word2.littleEndian)
            words.append(record.word3.littleEndian)
            words.append(record.word4.littleEndian)
            words.append(record.word5.littleEndian)
            words.append(record.word6.littleEndian)
            words.append(record.word7.littleEndian)
            words.append(record.word8.littleEndian)
            words.append(record.word9.littleEndian)
        }
        words.withUnsafeBytes { table.append(contentsOf: $0) }
    }

    /// A read-only view of the file bytes shared by decode workers for the
    /// synchronous duration of the enclosing `withUnsafeBytes`; every
    /// `concurrentPerform` worker has joined before that pointer can go away.
    private struct SharedBytes: @unchecked Sendable {
        let raw: UnsafeRawBufferPointer

        func record(at offset: Int, bodySize: UInt64, stringCount: UInt32) -> CompactMetadataRecordDecodeInput {
            func word(_ index: Int) -> UInt64 {
                UInt64(littleEndian: raw.loadUnaligned(
                    fromByteOffset: offset + index * MemoryLayout<UInt64>.size, as: UInt64.self
                ))
            }
            return CompactMetadataRecordDecodeInput(
                word0: word(0), word1: word(1),
                word2: word(2), word3: word(3), word4: word(4),
                word5: word(5), word6: word(6),
                word7: word(7), word8: word(8),
                word9: word(9), bodySize: bodySize, stringCount: stringCount
            )
        }

        func string(_ range: Range<Int>) -> String? {
            String(bytes: raw.bindMemory(to: UInt8.self)[range], encoding: .utf8)
        }
    }

    private static func decodeChunks<T>(
        itemCount: Int,
        decode: @Sendable (Range<Int>) -> [T]?
    ) -> [T]? {
        let chunkCount = min(
            max(1, ProcessInfo.processInfo.activeProcessorCount) * 4,
            max(1, itemCount / parallelChunkSize)
        )
        if chunkCount <= 1 {
            return decode(0 ..< itemCount)
        }
        let chunkSize = (itemCount + chunkCount - 1) / chunkCount
        let results = LockedIndexedResults<[T]?>(count: chunkCount)
        DispatchQueue.concurrentPerform(iterations: chunkCount) { chunkIndex in
            let lower = chunkIndex * chunkSize
            let upper = min(lower + chunkSize, itemCount)
            results.store(decode(lower ..< upper), at: chunkIndex)
        }
        var combined: [T] = []
        combined.reserveCapacity(itemCount)
        for chunk in results.orderedResults() {
            guard let chunk else { return nil }
            combined.append(contentsOf: chunk)
        }
        return combined
    }

    static func decode(_ data: Data) -> (entries: [MetadataIndexEntry], bodyStart: Int)? {
        data.withUnsafeBytes { rawBytes in
            let bytes = rawBytes.bindMemory(to: UInt8.self)
            guard let scan = LeanParser.scanCompactMetadataIndex(bytes),
                  scan.stringRanges.count == scan.stringCount
            else { return nil }
            let count = scan.recordCount
            let stringCount = scan.stringCount
            let bodyStart = scan.bodyStart
            let stringRanges = scan.stringRanges
            let shared = SharedBytes(raw: rawBytes)
            guard let strings: [String] = decodeChunks(itemCount: stringCount, decode: { range in
                var chunk: [String] = []
                chunk.reserveCapacity(range.count)
                for index in range {
                    guard let string = shared.string(stringRanges[index]) else {
                        return nil
                    }
                    chunk.append(string)
                }
                return chunk
            }), strings[0].isEmpty else { return nil }
            let tableStart = scan.tableStart
            let bodySize = bytes.count - bodyStart
            guard let entries: [MetadataIndexEntry] = decodeChunks(itemCount: count, decode: { range in
                var chunk: [MetadataIndexEntry] = []
                chunk.reserveCapacity(range.count)
                for start in stride(from: range.lowerBound, to: range.upperBound, by: recordBatchSize) {
                    let end = min(start + recordBatchSize, range.upperBound)
                    let requests = (start ..< end).map { index in
                        shared.record(
                            at: tableStart + index * entrySize, bodySize: UInt64(bodySize),
                            stringCount: UInt32(stringCount)
                        )
                    }
                    guard let rows = LeanParser.runWordBatch(requests) else { return nil }
                    for row in rows {
                        guard row.valid, !strings[Int(row.fqName)].isEmpty else { return nil }
                        func optionalString(_ id: UInt64) -> String? {
                            id == .max ? nil : strings[Int(id)]
                        }
                        let record = CompactMetadataIndexRecord(
                            kind: kinds[Int(row.kind)], visibility: visibilities[Int(row.visibility)],
                            arity: Int(row.arity), flags: row.flags,
                            propertySetterVisibility: row.setterVisibility == .max
                                ? nil : visibilities[Int(row.setterVisibility)],
                            fqName: strings[Int(row.fqName)], mangledName: strings[Int(row.mangledName)],
                            receiverOwnerFQName: optionalString(row.receiverOwner),
                            defaultStubExternalLinkName: optionalString(row.defaultStub),
                            externalLinkName: optionalString(row.externalName),
                            propertyReceiverTypeSignature: optionalString(row.receiverType),
                            propertyGetterExternalLinkName: optionalString(row.getter),
                            nominalTypeParametersSignature: optionalString(row.typeParameters),
                            companionObjectFQName: optionalString(row.companion),
                            objectInitializerLinkName: optionalString(row.objectInit),
                            companionInitializerLinkName: optionalString(row.companionInit),
                            enumStaticInitLinkName: optionalString(row.enumInit)
                        )
                        chunk.append(MetadataIndexEntry(
                            offset: Int(row.offset), length: Int(row.length), compactRecord: record
                        ))
                    }
                }
                return chunk
            }) else { return nil }
            return (entries, bodyStart)
        }
    }
}

extension MetadataEncoder {
    package func serializeCompactIndexed(_ records: [MetadataRecord]) -> Data {
        let lines = serialize(records).split(whereSeparator: \.isNewline).dropFirst()
        var body = Data()
        var table = Data()
        var stringData = Data()
        var ids: [String: UInt32] = [:]
        func intern(_ value: String?) -> UInt32 {
            guard let value else { return 0 }
            if let id = ids[value] { return id }
            let id = UInt32(ids.count)
            ids[value] = id
            let bytes = Data(value.utf8)
            CompactMetadataIndex.append(UInt32(bytes.count), to: &stringData)
            stringData.append(bytes)
            return id
        }
        func optionalID(_ value: String?) -> UInt64 {
            value.map { UInt64(intern($0)) } ?? .max
        }
        var requests: [CompactMetadataRecordEncodeInput] = []
        requests.reserveCapacity(min(records.count, CompactMetadataIndex.recordBatchSize))
        _ = intern("")
        for (record, line) in zip(records, lines) {
            let callable = record.kind == .function || record.kind == .constructor
            let property = record.kind == .property || record.kind == .field
            let nominal = Self.nominalKinds.contains(record.kind)
            var flags: UInt32 = 0
            if callable && record.isSuspend { flags |= 1 << 0 }
            if callable && record.isInline { flags |= 1 << 1 }
            if callable && record.isOperator { flags |= 1 << 2 }
            if callable && record.isInfix { flags |= 1 << 3 }
            if callable && record.isOverride { flags |= 1 << 4 }
            if record.kind == .constructor, record.constructorVisibilityInherited { flags |= 1 << 21 }
            if record.isMemberExtension { flags |= 1 << 5 }
            if property && record.isMutable { flags |= 1 << 6 }
            if record.isDataClass { flags |= 1 << 7 }
            if record.isOpenClass { flags |= 1 << 8 }
            if record.isInnerClass { flags |= 1 << 9 }
            if record.isSealedClass { flags |= 1 << 10 }
            if record.isFunInterface { flags |= 1 << 11 }
            if record.isValueClass { flags |= 1 << 12 }
            if record.isExpect { flags |= 1 << 13 }
            if record.isActual { flags |= 1 << 14 }
            if nominal { flags |= 1 << 15 }
            if record.modality == .open { flags |= 1 << 16 }
            if record.modality == .abstract { flags |= 2 << 16 }
            let setterVisibility = property ? record.propertySetterVisibility : nil
            let bodyLine = Data((line + "\n").utf8)
            requests.append(CompactMetadataRecordEncodeInput(
                offset: UInt64(body.count), length: UInt64(bodyLine.count),
                arity: UInt32(callable ? record.arity : 0), flags: flags,
                kind: UInt32(CompactMetadataIndex.kinds.firstIndex(of: record.kind)!),
                visibility: UInt32(CompactMetadataIndex.visibilities.firstIndex(of: record.visibility)!),
                setterVisibility: setterVisibility.map { UInt64(CompactMetadataIndex.visibilities.firstIndex(of: $0)!) } ?? .max,
                fqName: intern(record.fqName), mangledName: intern(record.mangledName),
                receiverOwner: optionalID(record.receiverOwnerFQName),
                defaultStub: optionalID(callable ? record.defaultStubExternalLinkName : nil),
                externalName: optionalID(record.externalLinkName),
                receiverType: optionalID(property ? record.propertyReceiverTypeSignature : nil),
                getter: optionalID(property ? record.propertyGetterExternalLinkName : nil),
                typeParameters: optionalID(nominal ? record.nominalTypeParametersSignature : nil),
                companion: optionalID(nominal ? record.companionObjectFQName : nil),
                objectInit: optionalID(nominal ? record.objectInitializerLinkName : nil),
                companionInit: optionalID(nominal ? record.companionInitializerLinkName : nil),
                enumInit: optionalID(nominal ? record.enumStaticInitLinkName : nil)
            ))
            if requests.count == CompactMetadataIndex.recordBatchSize {
                CompactMetadataIndex.appendRecords(requests, to: &table)
                requests.removeAll(keepingCapacity: true)
            }
            body.append(bodyLine)
        }
        CompactMetadataIndex.appendRecords(requests, to: &table)
        var result = CompactMetadataIndex.magic
        CompactMetadataIndex.append(UInt32(records.count), to: &result)
        CompactMetadataIndex.append(UInt32(ids.count), to: &result)
        CompactMetadataIndex.append(UInt32(stringData.count), to: &result)
        CompactMetadataIndex.append(UInt32(CompactMetadataIndex.entrySize), to: &result)
        result.append(stringData)
        result.append(table)
        result.append(body)
        return result
    }

    package static func compactInlineKIRMangledNames(in data: Data) -> [String]? {
        guard data.starts(with: CompactMetadataIndex.magic), let file = IndexedMetadataFile(data: data) else { return nil }
        return file.entries.compactMap { entry in
            guard let record = entry.compactRecord, record.isInline else { return nil }
            return record.mangledName
        }
    }
}
