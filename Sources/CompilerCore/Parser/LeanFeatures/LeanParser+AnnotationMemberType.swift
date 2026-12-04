extension LeanParser {
    static func annotationMemberType(bytes: [UInt8], nodeCount: Int) -> Bool? {
        guard let result = runScan(AnnotationMemberTypeInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount)
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 1 else {
            return nil
        }
        return result.words[0] == 1
    }
}
