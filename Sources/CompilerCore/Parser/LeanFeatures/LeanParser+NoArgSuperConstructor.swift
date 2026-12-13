enum NoArgSuperConstructorPlan: Equatable {
    case delegate(Int)
    case implicitEnumSuper
    case missingSuper
}

extension LeanParser {
    static func noArgSuperConstructor(
        candidates: [(arity: Int, defaultFlags: [Bool])],
        isEnum: Bool
    ) -> NoArgSuperConstructorPlan? {
        var rows: [UInt64] = []
        for candidate in candidates {
            rows.append(UInt64(candidate.arity))
            rows.append(UInt64(candidate.defaultFlags.count))
            rows.append(contentsOf: candidate.defaultFlags.lazy.map { $0 ? 1 : 0 })
        }
        let input = NoArgSuperConstructorInput(
            candidates: rows,
            candidateCount: UInt64(candidates.count),
            isEnum: isEnum
        )
        guard let result = runScan(input) else { return nil }
        switch result.kind {
        case 1 where result.index < UInt64(candidates.count):
            return .delegate(Int(result.index))
        case 2:
            return .implicitEnumSuper
        case 3:
            return .missingSuper
        default:
            return nil
        }
    }
}
