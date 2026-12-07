extension LeanParser {
    enum LongBranchKind: UInt64 {
        case long = 0
        case nothing = 1
        case int = 2
        case other = 3
    }

    private static let longBranchLiteralCandidatesEntry = featureSymbol(
        "kswiftk_lean_batch_long_branch_literal_candidates", as: LeanBatchCall.EntryPoint.self
    )

    static func longBranchLiteralCandidates(_ kinds: [LongBranchKind], pairedCount: Int) -> [Int]? {
        let input = [UInt64(pairedCount)] + kinds.map(\.rawValue)
        guard case let .success(indices) = LeanBatchCall.invoke(
            longBranchLiteralCandidatesEntry, input: input, outputCapacity: pairedCount
        ), indices.allSatisfy({ $0 < UInt64(pairedCount) }) else {
            return nil
        }
        return indices.map(Int.init)
    }
}
