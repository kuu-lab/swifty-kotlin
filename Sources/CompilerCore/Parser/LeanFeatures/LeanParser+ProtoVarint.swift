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
}
