package enum LeanWasmPrimitiveOps {
    package enum Plan: Equatable {
        case opcode(UInt8)
        case comparison(UInt8)
        case identity
        case negate(UInt8)
    }

    private static let plans: [Plan] = {
        let operations = (0..<16).map(UInt64.init)
        let result = requireLeanResult(LeanParser.runScan(WasmPrimitiveOpsInput(operations: operations)))
        precondition(result.words.count == operations.count)
        return result.words.map { word in
            let opcode = UInt8(truncatingIfNeeded: word)
            switch word >> 8 {
            case 0: return .opcode(opcode)
            case 1: return .comparison(opcode)
            case 2: return .identity
            case 3: return .negate(opcode)
            default: preconditionFailure("Lean returned an invalid Wasm primitive operation")
            }
        }
    }()

    package static func binary(_ operation: KIRBinaryOp) -> Plan {
        let index: Int = switch operation {
        case .add: 0
        case .subtract: 1
        case .multiply: 2
        case .divide: 3
        case .modulo: 4
        case .equal: 5
        case .notEqual: 6
        case .lessThan: 7
        case .lessOrEqual: 8
        case .greaterThan: 9
        case .greaterOrEqual: 10
        case .logicalAnd: 11
        case .logicalOr: 12
        }
        return plans[index]
    }

    package static func unary(_ operation: KIRUnaryOp) -> Plan {
        let index: Int = switch operation {
        case .not: 13
        case .unaryPlus: 14
        case .unaryMinus: 15
        }
        return plans[index]
    }
}
