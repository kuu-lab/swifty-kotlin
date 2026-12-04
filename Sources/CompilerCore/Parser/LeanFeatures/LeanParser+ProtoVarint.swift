import Foundation

extension LeanParser {
    static func decodeProtoVarint(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) -> (result: Result<UInt64, KlibFormatError>, consumed: Int)? {
        let remaining = bytes.endIndex - position
        // Varints never exceed ten bytes; capping the slice preserves the
        // truncated/overflow verdicts while avoiding a copy of the tail.
        let slice = [UInt8](bytes[position ..< min(bytes.endIndex, position + min(remaining, 10))])
        guard let result = runScan(ProtoVarintInput(bytes: slice)) else { return nil }
        let consumed = Int(result.consumed)
        guard consumed <= min(10, remaining) else { return nil }
        switch result.outcome {
        case 0: return (.success(result.value), consumed)
        case 1: return (.failure(.corruptProto("truncated varint")), consumed)
        case 2: return (.failure(.corruptProto("varint exceeds 64 bits")), consumed)
        default: return nil
        }
    }

    static func decodeProtoLengthDelimited(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) -> Result<Range<Int>, KlibFormatError>? {
        let remaining = bytes[position...]
        let prefix = Array(remaining.prefix(10))
        guard let result = runScan(ProtoLengthDelimitedInput(bytes: prefix, available: UInt64(remaining.count))) else {
            return nil
        }
        switch result.outcome {
        case 0:
            guard result.payloadStart > 0, result.payloadStart <= UInt64(prefix.count),
                  result.payloadLength <= UInt64(remaining.count) - result.payloadStart else { return nil }
            let start = position + Int(result.payloadStart)
            return .success(start ..< start + Int(result.payloadLength))
        case 1: return .failure(.corruptProto("truncated varint"))
        case 2: return .failure(.corruptProto("varint exceeds 64 bits"))
        case 3: return .failure(.corruptProto("length-delimited field is too large"))
        case 4: return .failure(.corruptProto("truncated length-delimited field"))
        default: return nil
        }
    }
}
