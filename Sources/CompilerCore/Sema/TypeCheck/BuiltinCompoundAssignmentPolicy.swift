enum BuiltinCompoundAssignmentPolicy {
    enum Availability: UInt8 {
        case unavailable = 0
        case allowed = 1
        case invalidChar = 2
    }

    private enum Operation: UInt8 {
        case add = 0
        case subtract = 1
        case otherArithmetic = 2
        case nonArithmetic = 3

        init(_ op: BinaryOp) {
            self = switch op {
            case .add: .add
            case .subtract: .subtract
            case .multiply, .divide, .modulo: .otherArithmetic
            default: .nonArithmetic
            }
        }
    }

    private enum Operand: UInt8 {
        case other = 0
        case int = 1
        case otherNumeric = 2
        case unsignedNumeric = 3
        case char = 4
        case nullableChar = 5
        case string = 6
        case nullableString = 7
        case normalizedString = 8
        case nothing = 9

        init(_ type: TypeID, types: TypeSystem) {
            switch types.kind(of: type) {
            case .primitive(.int, .nonNull):
                self = .int
            case .primitive(.char, .nonNull):
                self = .char
            case .primitive(.char, _):
                self = .nullableChar
            case .primitive(.boolean, _):
                self = .other
            case .primitive(_, .nonNull):
                self = types.isUnsigned(type) ? .unsignedNumeric : .otherNumeric
            case .stringStruct(.nonNull):
                self = .string
            case .stringStruct:
                self = .nullableString
            case .nothing(.nonNull):
                self = .nothing
            case .intersection:
                self = switch types.makeNonNullable(type) {
                case types.charType: .nullableChar
                case types.stringType: .normalizedString
                default: .other
                }
            default:
                self = .other
            }
        }
    }

    static func availability(op: BinaryOp, lhs: TypeID, rhs: TypeID, sema: SemaModule) -> Availability {
        let types = sema.types
        let primitiveRHS = resolvePrimitiveArithmeticUpperBound(of: rhs, types: types, symbols: sema.symbols) ?? rhs
        let decision = evaluate(
            op: Operation(op), lhs: lhs, rhs: primitiveRHS, rhsApproximated: primitiveRHS != rhs, types: types
        )
        return requireLeanResult(Availability(rawValue: decision.availability))
    }

    static func invalidCharArithmetic(op: BinaryOp, lhs: TypeID, rhs: TypeID, types: TypeSystem) -> Bool {
        let operation = Operation(op)
        guard operation != .nonArithmetic,
              types.makeNonNullable(lhs) == types.charType || types.makeNonNullable(rhs) == types.charType
        else { return false }
        return evaluate(op: operation, lhs: lhs, rhs: rhs, rhsApproximated: false, types: types)
            .invalidCharArithmetic != 0
    }

    private static func evaluate(
        op: Operation,
        lhs: TypeID,
        rhs: TypeID,
        rhsApproximated: Bool,
        types: TypeSystem
    ) -> BuiltinCompoundAssignmentResult {
        requireLeanResult(LeanParser.builtinCompoundAssignmentDecision(
            BuiltinCompoundAssignmentInput(
                operation: op.rawValue,
                lhs: Operand(lhs, types: types).rawValue,
                rhs: Operand(rhs, types: types).rawValue,
                rhsApproximated: rhsApproximated ? 1 : 0
            )
        ))
    }
}
