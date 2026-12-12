extension LeanParser {
    static func consolePrintPrimitive(
        for argument: KIRExprID, in instructions: [KIRInstruction], interner: StringInterner
    ) -> PrimitiveType? {
        var indexes: [KIRExprID: UInt64] = [argument: 0]
        func index(of expression: KIRExprID) -> UInt64 {
            if let index = indexes[expression] {
                return index
            }
            let index = UInt64(indexes.count)
            indexes[expression] = index
            return index
        }

        var words: [UInt64] = []
        for instruction in instructions {
            switch instruction {
            case let .copy(from, to):
                words.append(contentsOf: [index(of: to), 0, index(of: from)])
            case let .call(_, callee, _, result?, _, _, _, _):
                let name = interner.resolve(callee).utf8
                words.append(contentsOf: [index(of: result), 1, UInt64(name.count)])
                words.append(contentsOf: name.lazy.map(UInt64.init))
            default:
                break
            }
        }

        guard let result = runScan(ConsolePrintPrimitiveInput(words: words, nodeCount: UInt64(indexes.count))) else {
            preconditionFailure("Lean console print primitive inference is unavailable")
        }
        switch result.primitive {
        case 0: return nil
        case 1: return .boolean
        case 2: return .char
        case 3: return .int
        case 4: return .long
        case 5: return .float
        case 6: return .double
        case 7: return .ulong
        case 8: return .byte
        case 9: return .short
        default: preconditionFailure("Lean returned an invalid console print primitive")
        }
    }
}
