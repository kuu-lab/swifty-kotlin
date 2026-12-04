enum LeanLocalFunctionCaptureExpansion {
    static func expand(
        _ symbols: [SymbolID],
        localValues: [SymbolID: KIRExprID],
        delegateStorage: [SymbolID: KIRExprID],
        captureArguments: (SymbolID, KIRExprID) -> [KIRExprID],
        symbolReference: (KIRExprID) -> SymbolID?
    ) -> [SymbolID] {
        guard symbols.contains(where: { symbol in
            guard let value = localValues[symbol] else { return false }
            return !captureArguments(symbol, value).isEmpty
        }) else {
            return symbols
        }

        var words = [UInt64(symbols.count), UInt64(localValues.count), UInt64(delegateStorage.count)]
        words.append(contentsOf: symbols.map { encode($0.rawValue) })
        for bindings in [localValues, delegateStorage] {
            for (symbol, value) in bindings {
                words.append(encode(symbol.rawValue))
                words.append(encode(value.rawValue))
            }
        }
        for (symbol, value) in localValues {
            let arguments = captureArguments(symbol, value)
            guard !arguments.isEmpty else { continue }
            words.append(encode(symbol.rawValue))
            words.append(UInt64(arguments.count))
            for argument in arguments {
                words.append(encode(argument.rawValue))
                words.append(symbolReference(argument).map { encode($0.rawValue) } ?? UInt64.max)
            }
        }

        let result = requireLeanResult(LeanParser.runScan(LocalFunctionCaptureExpansionInput(values: words)))
        precondition(result.valid, "Invalid KIR local function capture expansion input")
        return result.captures.map { SymbolID(rawValue: Int32(bitPattern: UInt32($0))) }
    }

    private static func encode(_ rawValue: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: rawValue))
    }
}
