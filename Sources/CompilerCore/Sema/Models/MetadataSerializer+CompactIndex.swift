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
        CompactIndexScalarCodec.append(value, to: &data)
    }

    // Match the legacy join/split semantics without constructing the joined
    // text. Printable ASCII and tabs cannot contain a newline. Any other
    // control or non-ASCII byte takes the original Character-based splitter,
    // including CRLF, Unicode line separators, and empty fragments.
    static func forEachBodyFragment(in line: String, _ consume: (Substring) -> Void) {
        if line.utf8.contains(where: { $0 >= 0x7f || ($0 < 0x20 && $0 != 0x09) }) {
            for fragment in line.split(whereSeparator: \.isNewline) {
                consume(fragment)
            }
        } else if !line.isEmpty {
            consume(line[...])
        }
    }

    static func appendBodyLine(_ line: Substring, to body: inout Data) -> (offset: Int, length: Int) {
        let offset = body.count
        let appended = line.utf8.withContiguousStorageIfAvailable { bytes -> Bool in
            if let base = bytes.baseAddress { body.append(base, count: bytes.count) }
            return true
        } ?? false
        if !appended { body.append(Data(line.utf8)) }
        body.append(0x0a)
        return (offset, body.count - offset)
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

        func records(in range: Range<Int>, tableStart: Int, bodySize: UInt64, stringCount: UInt32) -> [CompactMetadataRecordDecodeInput] {
            var requests: [CompactIndexScalarDecodeInput] = []
            requests.reserveCapacity(range.count * 10)
            for index in range {
                let start = tableStart + index * CompactMetadataIndex.entrySize
                for wordOffset in stride(from: start, to: start + CompactMetadataIndex.entrySize, by: MemoryLayout<UInt64>.size) {
                    requests.append(CompactIndexScalarDecodeInput(
                        b0: raw[wordOffset], b1: raw[wordOffset + 1],
                        b2: raw[wordOffset + 2], b3: raw[wordOffset + 3],
                        b4: raw[wordOffset + 4], b5: raw[wordOffset + 5],
                        b6: raw[wordOffset + 6], b7: raw[wordOffset + 7]
                    ))
                }
            }
            guard let decoded = LeanParser.runWordBatch(requests) else {
                preconditionFailure("Lean compact index scalar decoder is unavailable")
            }
            return range.indices.map { index in
                let start = (index - range.lowerBound) * 10
                return CompactMetadataRecordDecodeInput(
                    word0: decoded[start].bits, word1: decoded[start + 1].bits,
                    word2: decoded[start + 2].bits, word3: decoded[start + 3].bits,
                    word4: decoded[start + 4].bits, word5: decoded[start + 5].bits,
                    word6: decoded[start + 6].bits, word7: decoded[start + 7].bits,
                    word8: decoded[start + 8].bits, word9: decoded[start + 9].bits,
                    bodySize: bodySize, stringCount: stringCount
                )
            }
        }

        func string(_ range: Range<Int>) -> String? {
            String(bytes: raw.bindMemory(to: UInt8.self)[range], encoding: .utf8)
        }
    }

    struct DecodeChunkPlan: Sendable {
        private let itemCount: Int
        private let chunkSize: Int

        init(itemCount: Int, chunkCount: Int) {
            precondition(itemCount >= 0 && chunkCount > 0)
            self.itemCount = itemCount
            chunkSize = itemCount / chunkCount + (itemCount % chunkCount == 0 ? 0 : 1)
        }

        func range(at chunkIndex: Int) -> Range<Int> {
            precondition(chunkIndex >= 0)
            guard chunkSize > 0 else { return 0 ..< 0 }
            // Ceil-sized chunks can exhaust the input before the last worker.
            // Bound the multiplication and addition before forming the range.
            let lower = chunkIndex > itemCount / chunkSize ? itemCount : chunkIndex * chunkSize
            let upper = lower + min(chunkSize, itemCount - lower)
            return lower ..< upper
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
        let plan = DecodeChunkPlan(itemCount: itemCount, chunkCount: chunkCount)
        let results = LockedIndexedResults<[T]?>(count: chunkCount)
        DispatchQueue.concurrentPerform(iterations: chunkCount) { chunkIndex in
            results.store(decode(plan.range(at: chunkIndex)), at: chunkIndex)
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
                    let requests = shared.records(
                        in: start ..< end, tableStart: tableStart,
                        bodySize: UInt64(bodySize), stringCount: UInt32(stringCount)
                    )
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
    // Reservations are hints for producer-owned buffers, not format limits.
    // Bound the optional eager allocation and retain the existing append path
    // for larger outputs or any arithmetic that would overflow.
    static let compactAssemblyReservationLimit = 64 * 1024 * 1024

    static func compactAssemblyCapacity(_ lengths: [Int]) -> Int? {
        var total = 0
        for length in lengths {
            guard length >= 0, length <= compactAssemblyReservationLimit - total else {
                return nil
            }
            total += length
        }
        return total
    }

    package func serializeCompactIndexed(_ records: [MetadataRecord]) -> Data {
        // Each record line begins with a nonempty kind. Consequently the
        // global legacy fragmentation always supplies at least one line per
        // record, even for fields containing newlines. Keep the original
        // zip/truncation order while rendering only the fragments needed by
        // the current row; no complete String and Substring arrays are held.
        let strings = LeanParser.compactMetadataStrings(records.lazy.flatMap { Self.compactStringFields($0) })
        var body = Data()
        var table = Data()
        let rowCount = records.count
        if rowCount <= Self.compactAssemblyReservationLimit / CompactMetadataIndex.entrySize {
            table.reserveCapacity(rowCount * CompactMetadataIndex.entrySize)
        }
        var stringIndexOffset = 0
        var requests: [CompactMetadataRecordEncodeInput] = []
        requests.reserveCapacity(min(records.count, CompactMetadataIndex.recordBatchSize))
        var recordIndex = 0
        func appendBodyFragment(_ line: Substring) {
            // Legacy zip consumes a single record for every fragment, not
            // every original line. Ignore extra fragments after the last row.
            guard recordIndex < records.count else { return }
            let record = records[recordIndex]
            recordIndex += 1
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
            let bodyRange = CompactMetadataIndex.appendBodyLine(line, to: &body)
            let ids = strings.indices[stringIndexOffset ..< stringIndexOffset + 12]
            let base = ids.startIndex
            stringIndexOffset += 12
            requests.append(CompactMetadataRecordEncodeInput(
                offset: UInt64(bodyRange.offset), length: UInt64(bodyRange.length),
                arity: UInt32(callable ? record.arity : 0), flags: flags,
                kind: UInt32(CompactMetadataIndex.kinds.firstIndex(of: record.kind)!),
                visibility: UInt32(CompactMetadataIndex.visibilities.firstIndex(of: record.visibility)!),
                setterVisibility: setterVisibility.map { UInt64(CompactMetadataIndex.visibilities.firstIndex(of: $0)!) } ?? .max,
                fqName: ids[base], mangledName: ids[base + 1],
                receiverOwner: UInt64(ids[base + 2]), defaultStub: UInt64(ids[base + 3]), externalName: UInt64(ids[base + 4]),
                receiverType: UInt64(ids[base + 5]), getter: UInt64(ids[base + 6]), typeParameters: UInt64(ids[base + 7]),
                companion: UInt64(ids[base + 8]), objectInit: UInt64(ids[base + 9]),
                companionInit: UInt64(ids[base + 10]), enumInit: UInt64(ids[base + 11])
            ))
            if requests.count == CompactMetadataIndex.recordBatchSize {
                CompactMetadataIndex.appendRecords(requests, to: &table)
                requests.removeAll(keepingCapacity: true)
            }
        }
        for record in records {
            guard recordIndex < records.count else { break }
            CompactMetadataIndex.forEachBodyFragment(
                in: serializedMetadataLine(record), appendBodyFragment
            )
        }
        CompactMetadataIndex.appendRecords(requests, to: &table)
        var result = CompactMetadataIndex.magic
        CompactMetadataIndex.append(UInt32(records.count), to: &result)
        CompactMetadataIndex.append(strings.entryCount, to: &result)
        CompactMetadataIndex.append(UInt32(strings.table.count), to: &result)
        CompactMetadataIndex.append(UInt32(CompactMetadataIndex.entrySize), to: &result)
        if let capacity = Self.compactAssemblyCapacity([
            result.count, strings.table.count, table.count, body.count,
        ]) {
            result.reserveCapacity(capacity)
        }
        result.append(strings.table)
        result.append(table)
        result.append(body)
        return result
    }

    private static func compactStringFields(_ record: MetadataRecord) -> [String?] {
        let callable = record.kind == .function || record.kind == .constructor
        let property = record.kind == .property || record.kind == .field
        let nominal = nominalKinds.contains(record.kind)
        return [
            record.fqName,
            record.mangledName,
            record.receiverOwnerFQName,
            callable ? record.defaultStubExternalLinkName : nil,
            record.externalLinkName,
            property ? record.propertyReceiverTypeSignature : nil,
            property ? record.propertyGetterExternalLinkName : nil,
            nominal ? record.nominalTypeParametersSignature : nil,
            nominal ? record.companionObjectFQName : nil,
            nominal ? record.objectInitializerLinkName : nil,
            nominal ? record.companionInitializerLinkName : nil,
            nominal ? record.enumStaticInitLinkName : nil,
        ]
    }

    package static func compactInlineKIRMangledNames(in data: Data) -> [String]? {
        guard let file = IndexedMetadataFile(data: data) else { return nil }
        return file.entries.compactMap { entry in
            entry.compactRecord.isInline ? entry.compactRecord.mangledName : nil
        }
    }
}
