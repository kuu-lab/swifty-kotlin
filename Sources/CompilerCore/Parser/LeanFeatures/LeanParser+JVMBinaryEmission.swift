package enum LeanJVMBinaryEmission {
    package enum Plan: Equatable {
        case opcode(UInt8)
        case unsignedDivision(remainder: Bool)
        case referenceEquality(negated: Bool)
        case numericComparison(branch: UInt8, prelude: UInt8?, unsigned: Bool)
        case unsupported
    }

    private typealias Operation = LeanBindings.Runtime.JVMBinaryEmission.BinaryOperation
    private typealias Carrier = LeanBindings.Runtime.JVMBinaryEmission.StackCarrier

    private static let plans: [JVMBinaryEmissionResult] = Operation.allCases.flatMap { operation in
        Carrier.allCases.flatMap { carrier in
            (0..<8).map { flags in
                requireLeanResult(LeanParser.bindings?.scalars.jVMBinaryEmission.call(JVMBinaryEmissionInput(
                    operation: operation, carrier: carrier,
                    unsignedWord: flags & 1 != 0,
                    unsignedShift: flags & 2 != 0,
                    referenceLike: flags & 4 != 0
                )))
            }
        }
    }

    package static func plan(_ op: BinaryOp, left: JVMValueType) -> Plan {
        let operation: Operation = switch op {
        case .add: .add
        case .subtract: .subtract
        case .multiply: .multiply
        case .divide: .divide
        case .modulo: .modulo
        case .equal: .equal
        case .notEqual: .notEqual
        case .lessThan: .lessThan
        case .lessOrEqual: .lessOrEqual
        case .greaterThan: .greaterThan
        case .greaterOrEqual: .greaterOrEqual
        case .bitwiseAnd: .bitwiseAnd
        case .bitwiseOr: .bitwiseOr
        case .bitwiseXor: .bitwiseXor
        case .shl: .shl
        case .shr: .shr
        case .ushr: .ushr
        default: .other
        }
        let carrier: Carrier = switch left.stackType {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .boolean: .boolean
        default: .other
        }
        let flags = (left == .uint || left == .ulong ? 1 : 0)
            | (left.unsignedName == nil ? 0 : 2) | (left.referenceName == nil ? 0 : 4)
        let result = plans[(Int(operation.rawValue) * Carrier.allCases.count + Int(carrier.rawValue)) * 8 + flags]
        return switch result.emission {
        case .opcode: .opcode(result.opcode)
        case .divideUnsigned: .unsignedDivision(remainder: false)
        case .remainderUnsigned: .unsignedDivision(remainder: true)
        case .referenceEquality: .referenceEquality(negated: result.negateEquality)
        case .numericComparison:
            .numericComparison(branch: result.opcode, prelude: result.comparisonPrelude, unsigned: result.compareUnsigned)
        case .unsupported: .unsupported
        }
    }
}
