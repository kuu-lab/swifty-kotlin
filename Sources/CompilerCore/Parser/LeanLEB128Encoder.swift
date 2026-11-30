public enum LeanLEB128Encoder {
    public static func unsigned(_ value: UInt64) -> [UInt8]? {
        LeanParser.unsignedLEB128(value)
    }

    public static func signed(_ value: Int64) -> [UInt8]? {
        LeanParser.signedLEB128(value)
    }
}
