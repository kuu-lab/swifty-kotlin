extension LeanParser {
    static func sequenceTerminalPlan(
        names: [UInt8],
        hasResolvedSymbol: Bool,
        isFunctionSymbol: Bool,
        sourceBackedSymbol: Bool,
        hasReceiver: Bool,
        receiverKind: UInt64,
        argumentCount: Int
    ) -> [UInt64]? {
        runScan(SequenceTerminalPlanInput(
            names: names,
            hasResolvedSymbol: hasResolvedSymbol ? 1 : 0,
            isFunctionSymbol: isFunctionSymbol ? 1 : 0,
            sourceBackedSymbol: sourceBackedSymbol ? 1 : 0,
            hasReceiver: hasReceiver ? 1 : 0,
            receiverKind: receiverKind,
            argumentCount: UInt64(argumentCount)
        ))?.words
    }
}
