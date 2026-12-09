extension LeanParser {
    private static let callsInPlacePromotionEntry = featureSymbol(
        "kswiftk_lean_parser_calls_in_place_promotion", as: WordPlan.self
    )

    static func callsInPlacePromotionCandidates(
        isSafeCall: Bool,
        parameterSymbols: [SymbolID],
        parameterMapping: [Int: Int],
        effects: [ContractCallsInPlaceEffect],
        initializedByArgument: [[SymbolID]]
    ) -> [SymbolID] {
        guard let entry = callsInPlacePromotionEntry else {
            preconditionFailure("Unable to run the bundled Lean callsInPlace promotion planner.")
        }

        var input: [UInt64] = [isSafeCall ? 1 : 0, UInt64(parameterSymbols.count)]
        input.append(contentsOf: parameterSymbols.map(symbolWord))
        input.append(UInt64(parameterMapping.count))
        for (argumentIndex, parameterIndex) in parameterMapping {
            input.append(UInt64(UInt(bitPattern: argumentIndex)))
            input.append(UInt64(UInt(bitPattern: parameterIndex)))
        }
        input.append(UInt64(effects.count))
        for effect in effects {
            input.append(symbolWord(effect.parameterSymbol))
            input.append(invocationKindWord(effect.kind))
        }
        input.append(UInt64(initializedByArgument.count))
        var captureCount = 0
        for symbols in initializedByArgument {
            input.append(UInt64(symbols.count))
            input.append(contentsOf: symbols.map(symbolWord))
            captureCount += symbols.count
        }

        var output = Array(repeating: UInt64(0), count: max(1, captureCount))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, captureCount)
            }
        }
        precondition(count <= UInt64(captureCount), "Invalid result from the Lean callsInPlace promotion planner.")
        return output.prefix(Int(count)).map { SymbolID(rawValue: Int32(bitPattern: UInt32($0))) }
    }

    private static func symbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }

    private static func invocationKindWord(_ kind: InvocationKind) -> UInt64 {
        switch kind {
        case .unknown: 0
        case .atMostOnce: 1
        case .atLeastOnce: 2
        case .exactlyOnce: 3
        }
    }
}
