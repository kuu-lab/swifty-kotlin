extension LeanParser {
    struct ExistingClassCallCandidate {
        let parameterTypes: [TypeID]?
        let otherClassConstructor: Bool
        let hidden: Bool
        let lowPriority: Bool
        let companionInvoke: Bool
    }

    static func selectClassConstructorCandidates(
        existing: [ExistingClassCallCandidate],
        constructorParameterTypes: [[TypeID]?]
    ) -> (retained: [Int], appended: [Int])? {
        var signatureKeys: [[TypeID]: UInt64] = [:]
        func signatureKey(_ types: [TypeID]?) -> UInt64 {
            guard let types else { return 0 }
            if let key = signatureKeys[types] { return key }
            let key = UInt64(signatureKeys.count) + 1
            signatureKeys[types] = key
            return key
        }

        var words: [UInt64] = []
        words.reserveCapacity(existing.count * 2 + constructorParameterTypes.count)
        for candidate in existing {
            var flags: UInt64 = 0
            if candidate.otherClassConstructor { flags |= 1 }
            if candidate.hidden { flags |= 2 }
            if candidate.lowPriority { flags |= 4 }
            if candidate.companionInvoke { flags |= 8 }
            words.append(signatureKey(candidate.parameterTypes))
            words.append(flags)
        }
        words.append(contentsOf: constructorParameterTypes.map(signatureKey))

        guard let result = runScan(ClassConstructorCandidatesInput(
            words: words, existingCount: UInt64(existing.count)
        )), let retainedCount = result.words.first,
              retainedCount <= UInt64(result.words.count - 1),
              let retained = orderedPositions(
                  result.words.dropFirst().prefix(Int(retainedCount)), count: existing.count
              ),
              let appended = orderedPositions(
                  result.words.dropFirst(Int(retainedCount) + 1), count: constructorParameterTypes.count
              )
        else { return nil }
        return (retained, appended)
    }

    static func selectAfterInheritedConstructorProbe(
        outerFallbackMembership: [Bool], hasViableInherited: Bool
    ) -> [Int]? {
        guard let result = runScan(InheritedConstructorFallbackInput(
            words: outerFallbackMembership.map { $0 ? 1 : 0 },
            hasViableInherited: hasViableInherited ? 1 : 0
        )) else { return nil }
        return orderedPositions(result.words[...], count: outerFallbackMembership.count)
    }

    private static func orderedPositions(_ words: ArraySlice<UInt64>, count: Int) -> [Int]? {
        var result: [Int] = []
        result.reserveCapacity(words.count)
        for word in words {
            guard word < UInt64(count), result.last.map({ UInt64($0) < word }) ?? true else {
                return nil
            }
            result.append(Int(word))
        }
        return result
    }
}
