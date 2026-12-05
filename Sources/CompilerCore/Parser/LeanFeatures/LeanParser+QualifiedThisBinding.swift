extension LeanParser {
    private static let qualifiedThisBindingScalar = QualifiedThisBindingScalar(resolve: resolveFeatureSymbol)

    static func qualifiedThisBinding(
        receiverParameter: SymbolID?,
        extensionReceiver: SymbolID?,
        objectSingleton: SymbolID?,
        localReceiver: SymbolID?
    ) -> (symbol: SymbolID?, useLocalType: Bool)? {
        func encode(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }

        guard let result = qualifiedThisBindingScalar?.call(QualifiedThisBindingInput(
            receiverParameter: encode(receiverParameter),
            extensionReceiver: encode(extensionReceiver),
            objectSingleton: encode(objectSingleton),
            localReceiver: encode(localReceiver)
        )) else {
            return nil
        }
        let symbol = result.hasSymbol == 0 ? nil : SymbolID(rawValue: Int32(bitPattern: result.symbol))
        return (symbol, result.useLocalType != 0)
    }
}
