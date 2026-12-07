extension LeanParser {
    static func decodeProtoFixed32(_ bytes: ArraySlice<UInt8>) throws -> (value: UInt32, consumed: Int) {
        let window = Array(bytes.prefix(4))
        guard let result = runScan(ProtoFixed32Input(bytes: window)) else {
            throw KlibFormatError.corruptProto("Lean fixed32 decoder unavailable")
        }
        guard result.success else {
            throw KlibFormatError.corruptProto("truncated fixed32")
        }
        return (result.value, Int(result.consumed))
    }
}
