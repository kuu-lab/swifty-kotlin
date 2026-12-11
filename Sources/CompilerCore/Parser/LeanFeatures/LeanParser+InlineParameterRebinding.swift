extension LeanParser {
    private enum RebindingEvent: UInt64 {
        case label = 0
        case copy = 1
        case symbolRef = 2
        case write = 3
    }

    private static let inlineParameterRebindingEntry = featureSymbol(
        "kswiftk_lean_batch_inline_parameter_rebinding", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineReboundSymbols(in body: [KIRInstruction]) -> Set<SymbolID>? {
        var words: [UInt64] = []
        var symbolRefCount = 0

        func append(_ event: RebindingEvent, _ expr: UInt64 = 0, _ operand: UInt64 = 0) {
            words.append(event.rawValue)
            words.append(expr)
            words.append(operand)
        }

        for instruction in body {
            switch instruction {
            case .label:
                append(.label)
            case let .copy(from, to):
                append(.copy, UInt64(UInt32(bitPattern: to.rawValue)), UInt64(UInt32(bitPattern: from.rawValue)))
            case let .constValue(result, .symbolRef(symbol)):
                append(.symbolRef, UInt64(UInt32(bitPattern: result.rawValue)), UInt64(UInt32(bitPattern: symbol.rawValue)))
                symbolRefCount += 1
            default:
                InlineDefinedExprIndex.forEachDefinedExpr(of: instruction) { expr in
                    append(.write, UInt64(UInt32(bitPattern: expr.rawValue)))
                }
            }
        }

        guard symbolRefCount > 0 else { return [] }
        guard case let .success(result) = LeanBatchCall.invoke(
            inlineParameterRebindingEntry, input: words, outputCapacity: symbolRefCount
        ) else { return nil }

        var rebound: Set<SymbolID> = []
        for word in result {
            guard let rawValue = UInt32(exactly: word) else { return nil }
            rebound.insert(SymbolID(rawValue: Int32(bitPattern: rawValue)))
        }
        return rebound
    }
}
