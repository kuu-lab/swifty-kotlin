extension LeanParser {
    static func acceptsCallArity(_ argumentCount: Int, signature: FunctionSignature) -> Bool {
        let defaults = signature.valueParameterHasDefaultValues
        let varargs = signature.valueParameterIsVararg
        let bytes = defaults.map { $0 ? UInt8(1) : 0 } + varargs.map { $0 ? UInt8(1) : 0 }
        let input = CallArityEligibilityInput(
            bytes: bytes, defaultCount: UInt64(defaults.count),
            parameterCount: UInt64(signature.parameterTypes.count), argumentCount: UInt64(argumentCount)
        )
        return requireLeanResult(runScan(input)).accepted != 0
    }

    static func positionalParameterIndex(_ argumentIndex: Int, signature: FunctionSignature) -> Int? {
        guard argumentIndex >= 0 else { return nil }
        let firstVararg = signature.valueParameterIsVararg.firstIndex(of: true)
        let input = PositionalParameterIndexInput(
            parameterCount: UInt64(signature.parameterTypes.count), argumentIndex: UInt64(argumentIndex),
            firstVarargPlusOne: firstVararg.map { UInt64($0) + 1 } ?? 0
        )
        let result = requireLeanResult(bindings?.scalars.positionalParameterIndex.call(input))
        switch result.slot {
        case 1: return argumentIndex
        case 2: return firstVararg
        default: return nil
        }
    }

    static func narrowedSamCandidateIndices(
        argumentMatches: [UInt8], candidateCount: Int, checkedArgumentCount: Int
    ) -> [Int] {
        let input = SamCandidateNarrowingInput(
            bytes: argumentMatches, candidateCount: UInt64(candidateCount),
            checkedArgumentCount: UInt64(checkedArgumentCount)
        )
        let result = requireLeanResult(runScan(input, capacityBoost: candidateCount))
        return result.words.map(Int.init)
    }
}
