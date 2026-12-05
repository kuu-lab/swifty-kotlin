import Foundation

package func serializeReflectionMetadataWithLean(records: [MetadataRecord]) -> Data? {
    LeanParser.reflectionMetadataSerialization(records: records)
}

extension LeanParser {
    /// Encodes reflection records as a transport byte stream and decodes the
    /// packed byte blob returned by the generated Lean word binding. All
    /// serialization decisions (simple-name selection, interning, saturation,
    /// offsets, and output bytes) are made by Lean.
    static func reflectionMetadataSerialization(records: [MetadataRecord]) -> Data? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(records.count * 40)

        func appendLE32(_ value: UInt32) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
            bytes.append(UInt8((value >> 16) & 0xff))
            bytes.append(UInt8((value >> 24) & 0xff))
        }
        func appendLE64(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                bytes.append(UInt8((value >> UInt64(shift)) & 0xff))
            }
        }
        func appendSignedMagnitude(_ value: Int) {
            bytes.append(value < 0 ? 1 : 0)
            appendLE64(UInt64(value.magnitude))
        }
        func appendStringLength(_ string: String) {
            appendLE32(UInt32(string.utf8.count))
        }

        for record in records {
            bytes.append(kindTransportOrdinal(record.kind))
            var flags: UInt8 = 0
            if record.isDataClass { flags |= 1 << 0 }
            if record.isSealedClass { flags |= 1 << 1 }
            if record.isValueClass { flags |= 1 << 2 }
            if record.isSuspend { flags |= 1 << 3 }
            if record.isInline { flags |= 1 << 4 }
            bytes.append(flags)
            appendSignedMagnitude(record.arity)

            bytes.append(record.declaredFieldCount == nil ? 0 : 1)
            appendSignedMagnitude(record.declaredFieldCount ?? 0)

            bytes.append(record.declaredInstanceSizeWords == nil ? 0 : 1)
            appendSignedMagnitude(record.declaredInstanceSizeWords ?? 0)

            bytes.append(record.superFQName == nil ? 0 : 1)
            appendStringLength(record.fqName)
            appendStringLength(record.superFQName ?? "")
            bytes.append(contentsOf: record.fqName.utf8)
            if let superFQName = record.superFQName {
                bytes.append(contentsOf: superFQName.utf8)
            }
        }

        // A deduplicated table cannot be larger than carrying every input
        // string plus one simple-name entry per record. The boost covers the
        // word-stream transport's output-capacity heuristic; it is not part of
        // the serialized format.
        let inputStringBytes = records.reduce(0) {
            $0 + $1.fqName.utf8.count + ($1.superFQName?.utf8.count ?? 0)
        }
        let byteUpperBound = 16 + records.count * 24 + 4 + records.count * 12 + inputStringBytes * 2
        guard let result = runScan(
            ReflectionMetadataSerializationInput(bytes: bytes, recordCount: UInt64(records.count)),
            capacityBoost: byteUpperBound / 8 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }

        let byteCount = Int(byteCountWord)
        let packed = Array(result.words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var output = Data()
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            output.append(UInt8((word >> shift) & 0xff))
        }
        return output
    }

    /// Transport-only encoding of the `SymbolKind` cases in declaration order.
    /// The emitted metadata ordinal is fixed by Lean's serializer. Shared by
    /// every Lean feature bridge that transports symbol kinds.
    static func kindTransportOrdinal(_ kind: SymbolKind) -> UInt8 {
        switch kind {
        case .package: return 0
        case .class: return 1
        case .interface: return 2
        case .object: return 3
        case .enumClass: return 4
        case .annotationClass: return 5
        case .typeAlias: return 6
        case .function: return 7
        case .constructor: return 8
        case .property: return 9
        case .field: return 10
        case .backingField: return 11
        case .typeParameter: return 12
        case .valueParameter: return 13
        case .local: return 14
        case .label: return 15
        }
    }
}
