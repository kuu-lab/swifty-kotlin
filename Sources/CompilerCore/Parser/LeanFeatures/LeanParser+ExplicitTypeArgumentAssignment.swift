extension LeanParser {
    // The Lean result uses UInt64.max for a hole (`_`) and for arguments at or
    // beyond the first out-of-range position; all other entries are type-parameter indexes.
    static func explicitTypeArgumentAssignmentTargets(
        argumentValidities: [Bool],
        isConstructor: Bool,
        hasConstructorOwner: Bool,
        enclosingOwnerTypeParameterCount: Int,
        memberClassTypeParameterCount: Int,
        typeParameterCount: Int
    ) -> [Int?]? {
        guard enclosingOwnerTypeParameterCount >= 0,
              memberClassTypeParameterCount >= 0,
              typeParameterCount >= 0
        else { return nil }
        guard let result = runScan(ExplicitTypeArgumentAssignmentInput(
            argumentValidities: argumentValidities.map { $0 ? 1 : 0 },
            isConstructor: isConstructor,
            hasConstructorOwner: hasConstructorOwner,
            enclosingOwnerTypeParameterCount: UInt64(enclosingOwnerTypeParameterCount),
            memberClassTypeParameterCount: UInt64(memberClassTypeParameterCount),
            typeParameterCount: UInt64(typeParameterCount)
        ), capacityBoost: argumentValidities.count + 1), result.targets.count == argumentValidities.count else {
            return nil
        }

        var targets: [Int?] = []
        targets.reserveCapacity(result.targets.count)
        for word in result.targets {
            if word == UInt64.max {
                targets.append(nil)
                continue
            }
            guard word < UInt64(typeParameterCount), word <= UInt64(Int.max) else { return nil }
            targets.append(Int(word))
        }
        return targets
    }
}
