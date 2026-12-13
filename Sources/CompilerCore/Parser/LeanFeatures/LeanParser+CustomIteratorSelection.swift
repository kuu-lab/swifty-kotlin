extension LeanParser {
    enum IteratorCandidateSearch: UInt8 {
        case iteratorMember = 0
        case hasNextMember = 1
        case nextMember = 2
        case bundledExtension = 3
    }

    struct IteratorCandidateFacts: OptionSet {
        let rawValue: UInt8

        static let hasSymbol = Self(rawValue: 1 << 0)
        static let hasNoParameters = Self(rawValue: 1 << 1)
        static let isOperator = Self(rawValue: 1 << 2)
        static let isSynthetic = Self(rawValue: 1 << 3)
        static let isSourceBacked = Self(rawValue: 1 << 4)
        static let isFunction = Self(rawValue: 1 << 5)
        static let hasExtensionReceiver = Self(rawValue: 1 << 6)
    }

    enum IteratorCandidateDecision: Equatable {
        case candidate(Int)
        case searchBundled
        case exhausted
    }

    static func selectIteratorCandidate(
        _ search: IteratorCandidateSearch,
        facts: some Collection<IteratorCandidateFacts>
    ) -> IteratorCandidateDecision {
        let input = CustomIteratorSelectionInput(bytes: facts.map(\.rawValue), search: search.rawValue)
        guard let result = runScan(input) else {
            preconditionFailure("Lean custom iterator selection is unavailable")
        }
        switch result.decision {
        case 0: return .searchBundled
        case 1: return .exhausted
        case let word where word - 2 < UInt64(facts.count): return .candidate(Int(word - 2))
        default: preconditionFailure("Lean returned an invalid custom iterator candidate index")
        }
    }
}
