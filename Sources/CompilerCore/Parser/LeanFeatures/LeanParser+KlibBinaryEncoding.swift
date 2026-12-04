extension LeanParser {
    static func klibBinaryEncoding(code: Int64, usesZigZag: Bool) -> KlibBinaryEncodingResult? {
        runWordBatch([KlibBinaryEncodingInput(
            code: UInt64(bitPattern: code),
            usesZigZag: usesZigZag ? 1 : 0
        )])?.first
    }
}
