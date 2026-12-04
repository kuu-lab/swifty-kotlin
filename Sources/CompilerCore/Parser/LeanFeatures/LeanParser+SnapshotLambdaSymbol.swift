extension LeanParser {
    static func encodeSnapshotLambdaSymbol(owner: ExprID, slot: Int) -> SymbolID? {
        let input = SnapshotLambdaSymbolEncodeInput(
            ownerBits: UInt32(bitPattern: owner.rawValue),
            slotBits: UInt64(bitPattern: Int64(slot))
        )
        guard let result = runWordBatch([input])?.first, result.valid else { return nil }
        return SymbolID(rawValue: Int32(bitPattern: result.symbolBits))
    }

    static func decodeSnapshotLambdaSymbol(_ symbol: SymbolID) -> (owner: ExprID, slot: Int)? {
        let input = SnapshotLambdaSymbolDecodeInput(symbolBits: UInt32(bitPattern: symbol.rawValue))
        guard let result = runWordBatch([input])?.first, result.valid else { return nil }
        return (ExprID(rawValue: Int32(bitPattern: result.owner)), Int(result.slot))
    }
}
