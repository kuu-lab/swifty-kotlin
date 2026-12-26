import Foundation

enum LeanInlineLambdaResolutionPlanner {
    struct ProducerCallSite {
        let calleeName: String
        let argumentSymbol: SymbolID?
        let captureArgument: KIRExprID?
    }

    struct Decision: Equatable {
        let symbol: SymbolID
        let captureArgument: KIRExprID?
    }

    static func resolve(
        producerCount: Int,
        directSymbol: SymbolID?,
        functionSymbols: Set<SymbolID>,
        producers: [ProducerCallSite]
    ) -> Decision? {
        guard let encodedProducerCount = UInt64(exactly: producerCount) else {
            preconditionFailure("Invalid Lean inline lambda producer count")
        }
        // Build the existing word layout in one array. Preserve both the
        // function-symbol iteration order and the ordered producer records,
        // but do not materialize temporary byte/word arrays for each name.
        var words: [UInt64] = [UInt64(functionSymbols.count)]
        for symbol in functionSymbols {
            words.append(symbolWord(symbol))
        }
        words.append(UInt64(producers.count))
        for producer in producers {
            let name = producer.calleeName.utf8
            words.append(UInt64(name.count))
            for byte in name {
                words.append(UInt64(byte))
            }
            words.append(producer.argumentSymbol == nil ? 0 : 1)
            words.append(producer.argumentSymbol.map(symbolWord) ?? 0)
            words.append(producer.captureArgument == nil ? 0 : 1)
            words.append(producer.captureArgument.map(expressionWord) ?? 0)
        }
        let input = InlineLambdaResolutionInput(
            words: words,
            producerCount: encodedProducerCount,
            hasDirectSymbol: directSymbol != nil,
            directSymbol: directSymbol.map(symbolWord) ?? 0
        )
        guard let result = LeanParser.runScan(input), result.valid else {
            preconditionFailure("LeanInlineLambdaResolutionPlanner did not return a valid result")
        }
        guard result.hasSymbol, let symbol = symbolID(result.symbol) else { return nil }
        let captureArgument: KIRExprID?
        if result.hasCapture {
            guard let decoded = expressionID(result.capture) else {
                preconditionFailure("LeanInlineLambdaResolutionPlanner returned an invalid capture")
            }
            captureArgument = decoded
        } else {
            captureArgument = nil
        }
        return Decision(symbol: symbol, captureArgument: captureArgument)
    }

    private static func symbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }

    private static func symbolID(_ word: UInt64) -> SymbolID? {
        guard let rawValue = UInt32(exactly: word) else { return nil }
        return SymbolID(rawValue: Int32(bitPattern: rawValue))
    }

    private static func expressionWord(_ expression: KIRExprID) -> UInt64 {
        UInt64(UInt32(bitPattern: expression.rawValue))
    }

    private static func expressionID(_ word: UInt64) -> KIRExprID? {
        guard let rawValue = UInt32(exactly: word) else { return nil }
        return KIRExprID(rawValue: Int32(bitPattern: rawValue))
    }
}
