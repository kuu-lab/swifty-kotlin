import Foundation

enum LeanSourceBackedFlatMapOverloadPlanner {
    enum Family {
        case sequence
        case iterable

        var word: UInt64 {
            switch self {
            case .sequence: 0
            case .iterable: 1
            }
        }
    }

    struct Candidate {
        let symbol: SymbolID
        let isFunction: Bool
        let isSourceBacked: Bool
        let hasSignature: Bool
        let parameterCount: Int
        let hasReceiver: Bool
        let receiverIsIterable: Bool
        let hasTransformFunction: Bool
        let transformReturnsSequence: Bool
    }

    static func select(
        family: Family,
        lambdaReturnsSequence: Bool,
        candidates: [Candidate]
    ) -> SymbolID? {
        var input: [UInt64] = [family.word, lambdaReturnsSequence ? 1 : 0, UInt64(candidates.count)]
        input.reserveCapacity(3 + candidates.count * 8)
        for candidate in candidates {
            input.append(candidate.isFunction ? 1 : 0)
            input.append(candidate.isSourceBacked ? 1 : 0)
            input.append(candidate.hasSignature ? 1 : 0)
            input.append(UInt64(candidate.parameterCount))
            input.append(candidate.hasReceiver ? 1 : 0)
            input.append(candidate.receiverIsIterable ? 1 : 0)
            input.append(candidate.hasTransformFunction ? 1 : 0)
            input.append(candidate.transformReturnsSequence ? 1 : 0)
        }
        let selected = requireLeanResult(LeanParser.sourceBackedFlatMapOverload(input))
        guard selected != UInt64.max else { return nil }
        guard let index = Int(exactly: selected), candidates.indices.contains(index) else {
            preconditionFailure("Lean selected an invalid source-backed flatMap overload index")
        }
        return candidates[index].symbol
    }
}
