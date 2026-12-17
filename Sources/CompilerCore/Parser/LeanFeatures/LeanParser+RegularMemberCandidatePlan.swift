extension LeanParser {
    static func regularMemberCandidatePlan(words: [UInt64]) -> [UInt64]? {
        runScan(RegularMemberCandidatePlanInput(words: words))?.candidateIndices
    }
}
