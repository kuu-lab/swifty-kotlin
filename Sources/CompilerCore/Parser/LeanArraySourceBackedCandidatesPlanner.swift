import Foundation

enum LeanArraySourceBackedCandidatesPlanner {
    struct Candidate {
        let symbol: SymbolID
        let hasTypeParameters: Bool
        let hasVararg: Bool
        let isSuspend: Bool
        let receiverType: TypeID
        let contextReceiverTypes: [TypeID]
        let parameterTypes: [TypeID]
        let labelMatches: Bool
    }

    static func select(
        userCandidates: [Candidate],
        sourceCandidates: [Candidate],
        suppressMatchingSingleArgumentSignature: Bool
    ) -> [SymbolID] {
        guard let userCount = UInt64(exactly: userCandidates.count),
              let sourceCount = UInt64(exactly: sourceCandidates.count)
        else {
            preconditionFailure("Array source-backed candidate count exceeds the Lean word ABI")
        }
        let candidates = userCandidates + sourceCandidates
        var words: [UInt64] = [
            userCount,
            sourceCount,
            suppressMatchingSingleArgumentSignature ? 1 : 0,
        ]
        words.reserveCapacity(3 + candidates.count * 8)
        for candidate in candidates {
            words.append(UInt64(bitPattern: Int64(candidate.symbol.rawValue)))
            words.append(candidate.hasTypeParameters ? 1 : 0)
            words.append(candidate.hasVararg ? 1 : 0)
            words.append(candidate.isSuspend ? 1 : 0)
            words.append(encode(candidate.receiverType))
            words.append(UInt64(candidate.contextReceiverTypes.count))
            words.append(contentsOf: candidate.contextReceiverTypes.map(encode))
            words.append(UInt64(candidate.parameterTypes.count))
            words.append(contentsOf: candidate.parameterTypes.map(encode))
            words.append(candidate.labelMatches ? 1 : 0)
        }
        guard let result = LeanParser.arraySourceBackedCandidates(
            words,
            candidateCount: candidates.count
        )
        else {
            preconditionFailure("Lean failed to select array source-backed candidates")
        }
        return result.map { word in
            guard let rawValue = Int32(exactly: Int64(bitPattern: word)) else {
                preconditionFailure("Lean returned an invalid array source-backed candidate ID")
            }
            return SymbolID(rawValue: rawValue)
        }
    }

    private static func encode(_ type: TypeID) -> UInt64 {
        UInt64(bitPattern: Int64(type.rawValue))
    }
}
