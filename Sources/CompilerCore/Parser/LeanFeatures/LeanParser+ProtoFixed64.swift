extension LeanParser {
    static func decodeProtoFixed64(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) throws -> (value: UInt64, consumed: Int) {
        let start = min(max(position, bytes.startIndex), bytes.endIndex)
        let window = Array(bytes[start...].prefix(8))
        // Rebase the offset into the copied window. A position before the slice
        // is encoded outside the window since the scan input is unsigned.
        let offset = position < start ? UInt64.max : UInt64(position - start)
        guard let result = runScan(ProtoFixed64Input(bytes: window, offset: offset)),
              let consumed = Int(exactly: result.consumed), consumed <= window.count else {
            throw KlibFormatError.corruptProto("Lean fixed64 decoder unavailable")
        }
        switch result.outcome {
        case 0: return (result.value, consumed)
        case 1: throw KlibFormatError.corruptProto("truncated fixed64")
        case 2: throw KlibFormatError.corruptProto("fixed64 offset out of range")
        default: throw KlibFormatError.corruptProto("Lean fixed64 decoder returned an invalid outcome")
        }
    }
}
