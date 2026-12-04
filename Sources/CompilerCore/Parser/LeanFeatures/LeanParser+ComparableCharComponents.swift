extension LeanParser {
    static func comparableCharComponents(
        bytes: [UInt8],
        candidateCount: Int,
        edgeCount: Int,
        badCount: Int
    ) -> [Int]? {
        guard let result = runScan(ComparableCharComponentsInput(
            bytes: bytes,
            candidateCount: UInt64(candidateCount),
            edgeCount: UInt64(edgeCount),
            badCount: UInt64(badCount)
        ), capacityBoost: candidateCount + 1), !result.words.isEmpty else { return nil }
        guard result.words[0] <= UInt64(Int.max), result.words.count == Int(result.words[0]) + 1 else { return nil }
        var seen: Set<Int> = []
        var indices: [Int] = []
        indices.reserveCapacity(Int(result.words[0]))
        for word in result.words.dropFirst() {
            guard word <= UInt64(Int.max), Int(word) < candidateCount, seen.insert(Int(word)).inserted else { return nil }
            indices.append(Int(word))
        }
        return indices
    }
}
