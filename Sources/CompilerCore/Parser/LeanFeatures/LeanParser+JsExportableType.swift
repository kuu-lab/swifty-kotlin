extension LeanParser {
    static func jsExportableType(bytes: [UInt8], nodeCount: Int, edgeCount: Int) -> Bool? {
        guard let result = runScan(JsExportableTypeInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount),
            edgeCount: UInt64(edgeCount)
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 1 else {
            return nil
        }
        return result.words[0] == 1
    }
}
