import Foundation

extension LeanParser {
    struct ProtoFieldScanEntry: Equatable {
        let field: UInt64
        let wire: UInt64
        let value: UInt64
        let payloadStart: Int
        let payloadLength: Int
    }

    static func scanProtoFields(
        _ bytes: ArraySlice<UInt8>
    ) -> Result<[ProtoFieldScanEntry], KlibFormatError>? {
        let maximumEntries = max(1, (bytes.count + 1) / 2)
        guard let result = runScan(
            ProtoFieldsInput(bytes: Array(bytes)),
            capacityBoost: max(3, 2 + maximumEntries * 5)
        ) else { return nil }
        let words = result.words
        guard let status = words.first else { return nil }
        if status == 0 {
            guard words.count >= 2 else { return nil }
            let entryCount = Int(words[1])
            guard entryCount <= maximumEntries, words.count == 2 + entryCount * 5 else { return nil }
            var entries: [ProtoFieldScanEntry] = []
            entries.reserveCapacity(entryCount)
            for index in 0 ..< entryCount {
                let offset = 2 + index * 5
                guard words[offset + 3] <= UInt64(Int.max), words[offset + 4] <= UInt64(Int.max) else {
                    return nil
                }
                entries.append(ProtoFieldScanEntry(
                    field: words[offset],
                    wire: words[offset + 1],
                    value: words[offset + 2],
                    payloadStart: Int(words[offset + 3]),
                    payloadLength: Int(words[offset + 4])
                ))
            }
            return .success(entries)
        }
        guard words.count == 3 else { return nil }
        let first = words[1]
        let second = words[2]
        let error: KlibFormatError
        switch status {
        case 1:
            error = .corruptProto("invalid field tag \(first)")
        case 2:
            error = .corruptProto("unsupported wire type \(first) on field \(second)")
        case 3:
            error = .corruptProto("truncated varint")
        case 4:
            error = .corruptProto("varint exceeds 64 bits")
        case 5:
            error = .corruptProto("length-delimited field is too large")
        case 6:
            error = .corruptProto("truncated length-delimited field")
        case 7:
            error = .corruptProto("truncated fixed32")
        case 8:
            error = .corruptProto("truncated fixed64")
        case 9:
            error = .corruptProto("internal protobuf scan limit")
        default:
            return nil
        }
        return .failure(error)
    }
}
