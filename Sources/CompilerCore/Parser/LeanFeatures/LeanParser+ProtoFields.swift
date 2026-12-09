import Foundation

extension LeanParser {
    struct ProtoFieldScanEntry: Equatable {
        let field: UInt64
        let wire: UInt64
        let value: UInt64
        let payloadStart: Int
        let payloadLength: Int
    }

    private static let protoFieldsEntry = featureSymbol(
        "kswiftk_lean_parser_proto_fields", as: WordPlan.self
    )

    /// Scans one protobuf message with the bundled Lean implementation.
    /// Payload positions are zero-based relative to the start of `bytes`.
    static func scanProtoFields(
        _ bytes: ArraySlice<UInt8>
    ) -> Result<[ProtoFieldScanEntry], KlibFormatError>? {
        guard let plan = protoFieldsEntry else { return nil }
        let input = bytes.map(UInt64.init)
        let inputStorage = input.isEmpty ? [0] : input
        let maximumEntries = max(1, (bytes.count + 1) / 2)
        var output = [UInt64](repeating: 0, count: max(3, 2 + maximumEntries * 5))
        let written = inputStorage.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written <= UInt64(output.count) else { return nil }
        let writtenCount = Int(written)
        if output[0] == 0 {
            guard writtenCount >= 2 else { return nil }
            let entryCount = Int(output[1])
            guard entryCount <= maximumEntries, writtenCount == 2 + entryCount * 5 else { return nil }
            var entries: [ProtoFieldScanEntry] = []
            entries.reserveCapacity(entryCount)
            for index in 0 ..< entryCount {
                let offset = 2 + index * 5
                guard output[offset + 3] <= UInt64(Int.max), output[offset + 4] <= UInt64(Int.max) else {
                    return nil
                }
                entries.append(ProtoFieldScanEntry(
                    field: output[offset],
                    wire: output[offset + 1],
                    value: output[offset + 2],
                    payloadStart: Int(output[offset + 3]),
                    payloadLength: Int(output[offset + 4])
                ))
            }
            return .success(entries)
        }
        guard writtenCount == 3 else { return nil }
        let first = output[1]
        let second = output[2]
        let error: KlibFormatError
        switch output[0] {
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
