extension LeanParser {
    struct IntroducedAtWrapperLayout {
        let prefixEnd: Int
        let valueEnd: Int
        let defaults: [Bool]
        let varargs: [Bool]
        let nonLocalReturns: [Bool]
        let unsafeVarianceIndices: [Int]
    }

    static func introducedAtWrapperLayout(
        parameterCount: Int,
        isInline: Bool,
        signature: FunctionSignature,
        retainedIndices: [Int],
        preservesDefaults: Bool
    ) throws -> IntroducedAtWrapperLayout? {
        guard retainedIndices.allSatisfy({ $0 >= 0 }) else { return nil }
        let defaults = signature.valueParameterHasDefaultValues
        let varargs = signature.valueParameterIsVararg
        let nonLocalReturns = signature.valueParameterAllowsNonLocalReturn
        let unsafeVarianceCount = signature.valueParameterUnsafeVarianceTypeParameterSymbols.count

        var words = defaults.map { $0 ? UInt64(1) : 0 }
        words.append(contentsOf: varargs.map { $0 ? 1 : 0 })
        words.append(contentsOf: nonLocalReturns.map { $0 ? 1 : 0 })
        words.append(contentsOf: retainedIndices.map(UInt64.init))
        guard let result = runScan(IntroducedAtWrapperInput(
            words: words,
            parameterCount: UInt64(parameterCount),
            valueCount: UInt64(signature.parameterTypes.count),
            reifiedCount: UInt64(signature.reifiedTypeParameterIndices.count),
            isInline: isInline,
            preservesDefaults: preservesDefaults,
            defaultCount: UInt64(defaults.count),
            varargCount: UInt64(varargs.count),
            nonLocalReturnCount: UInt64(nonLocalReturns.count),
            unsafeVarianceCount: UInt64(unsafeVarianceCount)
        )) else {
            throw CompilerPipelineError.invalidInput("Lean @IntroducedAt wrapper layout is unavailable.")
        }
        guard result.valid else { return nil }
        let unsafeVarianceIndices = zip(retainedIndices, result.metadata).compactMap { index, flags in
            (flags & 8) != 0 ? index : nil
        }
        guard result.prefixCount <= result.valueEnd,
              result.valueEnd <= UInt64(parameterCount),
              result.valueEnd - result.prefixCount == UInt64(signature.parameterTypes.count),
              result.metadata.count == retainedIndices.count,
              result.metadata.allSatisfy({ $0 < 16 }),
              retainedIndices.allSatisfy({ $0 < signature.parameterTypes.count }),
              unsafeVarianceIndices.allSatisfy({ $0 < unsafeVarianceCount })
        else {
            throw CompilerPipelineError.invalidInput("Lean @IntroducedAt wrapper layout is malformed.")
        }
        return IntroducedAtWrapperLayout(
            prefixEnd: Int(result.prefixCount),
            valueEnd: Int(result.valueEnd),
            defaults: result.metadata.map { ($0 & 1) != 0 },
            varargs: result.metadata.map { ($0 & 2) != 0 },
            nonLocalReturns: result.metadata.map { ($0 & 4) != 0 },
            unsafeVarianceIndices: unsafeVarianceIndices
        )
    }
}
