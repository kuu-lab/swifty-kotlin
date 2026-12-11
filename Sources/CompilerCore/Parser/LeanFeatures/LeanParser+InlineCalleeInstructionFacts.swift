import Foundation

struct InlineCalleeInstructionFactsResult {
    let inlineReturnCount: Int
    let hasValueReturn: Bool
    let hasReturnIfEqual: Bool
    let bodyOwnsNonLocalReturn: Bool
    let mergeSlotExprs: Set<KIRExprID>
}

extension LeanParser {
    private enum Event: UInt64 {
        case mergeWrite = 0
        case returnUnit = 1
        case returnValue = 2
        case returnIfEqual = 3
        case nonLocalReturn = 4
    }

    private static let inlineCalleeInstructionFactsEntry = featureSymbol(
        "kswiftk_lean_batch_inline_callee_instruction_facts", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineCalleeInstructionFacts(in function: KIRFunction) -> InlineCalleeInstructionFactsResult? {
        var events: [UInt64] = []
        events.reserveCapacity(function.body.count * 3)

        func expressionWord(_ expr: KIRExprID) -> UInt64 {
            UInt64(UInt32(bitPattern: expr.rawValue))
        }

        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue))
        }

        func append(_ event: Event, _ first: UInt64 = 0, _ second: UInt64 = 0) {
            events.append(event.rawValue)
            events.append(first)
            events.append(second)
        }

        for instruction in function.body {
            switch instruction {
            case let .copy(_, to):
                append(.mergeWrite, expressionWord(to))
            case let .call(_, _, _, result, _, _, _, _),
                 let .virtualCall(_, _, _, _, result, _, _, _):
                if let result { append(.mergeWrite, expressionWord(result)) }
            case let .binary(_, _, _, result), let .unary(_, _, result),
                 let .constValue(result, _), let .nullAssert(_, result),
                 let .loadGlobal(result, _):
                append(.mergeWrite, expressionWord(result))
            case .returnUnit:
                append(.returnUnit)
            case .returnValue:
                append(.returnValue)
            case .returnIfEqual:
                append(.returnIfEqual)
            case let .nonLocalReturn(_, target):
                switch target {
                case let .some(.function(symbol)):
                    append(.nonLocalReturn, 1, symbolWord(symbol))
                case .some(.importedFunction):
                    append(.nonLocalReturn, 2)
                case nil:
                    append(.nonLocalReturn)
                }
            default:
                break
            }
        }

        let eventCount = events.count / 3
        var input: [UInt64] = [symbolWord(function.symbol), UInt64(eventCount)]
        input.append(contentsOf: events)
        let result = LeanBatchCall.invoke(
            inlineCalleeInstructionFactsEntry,
            input: input,
            outputCapacity: eventCount + 5
        )
        guard case let .success(words) = result,
              words.count >= 5,
              let inlineReturnCount = Int(exactly: words[0]),
              words[1] <= 1,
              words[2] <= 1,
              words[3] <= 1,
              let mergeSlotCount = Int(exactly: words[4]),
              mergeSlotCount <= eventCount,
              words.count == 5 + mergeSlotCount
        else {
            return nil
        }

        var mergeSlotExprs: Set<KIRExprID> = []
        mergeSlotExprs.reserveCapacity(mergeSlotCount)
        for word in words.dropFirst(5) {
            guard let rawValue = UInt32(exactly: word) else { return nil }
            mergeSlotExprs.insert(KIRExprID(rawValue: Int32(bitPattern: rawValue)))
        }
        return InlineCalleeInstructionFactsResult(
            inlineReturnCount: inlineReturnCount,
            hasValueReturn: words[1] == 1,
            hasReturnIfEqual: words[2] == 1,
            bodyOwnsNonLocalReturn: words[3] == 1,
            mergeSlotExprs: mergeSlotExprs
        )
    }
}
