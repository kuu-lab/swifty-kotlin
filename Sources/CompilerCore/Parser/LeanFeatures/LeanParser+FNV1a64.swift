extension LeanParser {
    static func fnv1a64(state: UInt64, bytes: [UInt8]) -> UInt64? {
        runScan(FNV1a64Input(bytes: bytes, state: state))?.state
    }
}
