extension LeanParser {
    static func erasedBridgeCheck(
        bytes: [UInt8],
        nodeCount: Int,
        startRaw: UInt32,
        acceptsNullMode: Bool
    ) -> (acceptsNull: Bool, checkTypeRaw: UInt32?)? {
        guard let result = runScan(ErasedBridgeChecksInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount),
            startRaw: UInt64(startRaw),
            mode: acceptsNullMode ? 0 : 1
        )), result.words.count == 3 else { return nil }
        let accepts = result.words[0]
        let hasType = result.words[1]
        let raw = result.words[2]
        guard accepts <= 1, hasType <= 1, raw <= UInt64(UInt32.max) else { return nil }
        return (accepts == 1, hasType == 1 ? UInt32(raw) : nil)
    }
}
