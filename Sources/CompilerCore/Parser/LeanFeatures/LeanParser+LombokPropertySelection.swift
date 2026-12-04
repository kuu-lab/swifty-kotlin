extension LeanParser {
    /// Returns `[valid, count] + selected property indexes` from the Lean scan.
    static func lombokPropertySelection(bytes: [UInt8]) -> [Int]? {
        guard let result = runScan(
            LombokPropertySelectionInput(bytes: bytes),
            capacityBoost: bytes.count / 8 + 8
        ), result.words.count >= 2, result.words[0] == 1,
              result.words.count == 2 + Int(result.words[1])
        else { return nil }
        return result.words.dropFirst(2).map(Int.init)
    }
}
