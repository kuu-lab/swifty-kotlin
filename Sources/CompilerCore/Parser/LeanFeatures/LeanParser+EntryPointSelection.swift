extension LeanParser {
    static func entryPointSelection(
        bytes: [UInt8],
        hasExplicit: Bool,
        candidateCount: Int
    ) -> Int?? {
        guard let result = runScan(EntryPointSelectionInput(
            bytes: bytes,
            hasExplicit: hasExplicit ? 1 : 0,
            candidateCount: UInt64(candidateCount)
        )), result.words.count == 2 else { return nil }
        let found = result.words[0]
        let index = result.words[1]
        guard found <= 1, index <= UInt64(Int.max) else { return nil }
        if found == 0 { return .some(nil) }
        guard Int(index) < candidateCount else { return nil }
        return .some(Int(index))
    }
}
