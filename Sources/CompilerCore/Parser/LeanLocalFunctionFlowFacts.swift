enum LeanLocalFunctionFlowFacts {
    enum Root {
        case mutableLocal(stableReceiver: Bool)
        case immutableLocal(delegated: Bool)
        case property(stableTopLevel: Bool)
        case receiver
        case unsupported

        fileprivate var encoding: (kind: UInt64, flag: Bool) {
            switch self {
            case let .mutableLocal(stableReceiver): (0, stableReceiver)
            case let .immutableLocal(delegated): (1, delegated)
            case let .property(stableTopLevel): (2, stableTopLevel)
            case .receiver: (3, false)
            case .unsupported: (4, false)
            }
        }
    }

    struct Candidate {
        let isStable: Bool
        let root: Root
        let stableProperties: [Bool]
    }

    static func select(_ candidates: [Candidate]) -> [Bool] {
        guard !candidates.isEmpty else { return [] }
        var words: [UInt64] = []
        words.reserveCapacity(candidates.count * 4)
        for candidate in candidates {
            let (kind, flag) = candidate.root.encoding
            words.append(candidate.isStable ? 1 : 0)
            words.append(kind)
            words.append(flag ? 1 : 0)
            words.append(UInt64(candidate.stableProperties.count))
            for stable in candidate.stableProperties {
                words.append(stable ? 1 : 0)
            }
        }
        let result = requireLeanResult(LeanParser.runScan(LocalFunctionFlowFactsInput(
            words: words, factCount: UInt64(candidates.count)
        )))
        precondition(result.inherited.count == candidates.count && result.inherited.allSatisfy { $0 <= 1 },
                     "Lean returned invalid local-function flow facts")
        return result.inherited.map { $0 == 1 }
    }
}
