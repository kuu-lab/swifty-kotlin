public enum LeanDataClassArrayMemberPlanner {
    public enum Route: UInt8, Equatable, Sendable {
        case fallback = 0
        case contentExtension = 1
        case annotationArray = 2
    }

    public struct Decision: Equatable, Sendable {
        public let route: Route
        public let candidateIndex: UInt64
    }

    public static func decision(
        isAnnotationClass: Bool,
        isArrayLike: Bool,
        arrayClassSymbol: SymbolID,
        candidateReceiverClassSymbols: [SymbolID]
    ) -> Decision? {
        let input = DataClassArrayMemberPlanInput(
            candidateReceiverClassSymbols: candidateReceiverClassSymbols.map(symbolWord),
            arrayClassSymbol: symbolWord(arrayClassSymbol),
            isArrayLike: isArrayLike ? 1 : 0,
            isAnnotationClass: isAnnotationClass ? 1 : 0
        )
        guard let result = LeanParser.runScan(input),
              let route = Route(rawValue: result.route)
        else {
            return nil
        }
        return Decision(route: route, candidateIndex: result.candidateIndex)
    }

    public static func authoritativeDecision(
        isAnnotationClass: Bool,
        isArrayLike: Bool,
        arrayClassSymbol: SymbolID,
        candidateReceiverClassSymbols: [SymbolID]
    ) -> Decision {
        requireLeanResult(decision(
            isAnnotationClass: isAnnotationClass,
            isArrayLike: isArrayLike,
            arrayClassSymbol: arrayClassSymbol,
            candidateReceiverClassSymbols: candidateReceiverClassSymbols
        ))
    }

    private static func symbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }
}
