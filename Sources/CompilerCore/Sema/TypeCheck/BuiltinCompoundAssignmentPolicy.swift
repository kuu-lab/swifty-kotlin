enum BuiltinCompoundAssignmentPolicy {
    typealias Availability = LeanBindings.BuiltinCompoundAssignment.Availability
    private typealias Operation = LeanBindings.BuiltinCompoundAssignment.Operation
    private typealias Operand = LeanBindings.BuiltinCompoundAssignment.Operand

    private static func operation(_ op: BinaryOp) -> Operation {
        switch op {
        case .add: .add
        case .subtract: .subtract
        case .multiply, .divide, .modulo: .otherArithmetic
        default: .nonArithmetic
        }
    }

    private static func operand(_ type: TypeID, types: TypeSystem) -> Operand {
        switch types.kind(of: type) {
        case .primitive(.int, .nonNull):
            .int
        case .primitive(.char, .nonNull):
            .char
        case .primitive(.char, _):
            .nullableChar
        case .primitive(.boolean, _):
            .other
        case .primitive(_, .nonNull):
            types.isUnsigned(type) ? .unsignedNumeric : .otherNumeric
        case .stringStruct(.nonNull):
            .string
        case .stringStruct:
            .nullableString
        case .nothing(.nonNull):
            .nothing
        case .intersection:
            switch types.makeNonNullable(type) {
            case types.charType: .nullableChar
            case types.stringType: .normalizedString
            default: .other
            }
        default:
            .other
        }
    }

    static func availability(op: BinaryOp, lhs: TypeID, rhs: TypeID, sema: SemaModule) -> Availability {
        let types = sema.types
        let primitiveRHS = resolvePrimitiveArithmeticUpperBound(of: rhs, types: types, symbols: sema.symbols) ?? rhs
        let decision = evaluate(
            op: operation(op), lhs: lhs, rhs: primitiveRHS, rhsApproximated: primitiveRHS != rhs, types: types
        )
        return decision.availability
    }

    static func invalidCharArithmetic(op: BinaryOp, lhs: TypeID, rhs: TypeID, types: TypeSystem) -> Bool {
        let operation = operation(op)
        guard operation != .nonArithmetic,
              types.makeNonNullable(lhs) == types.charType || types.makeNonNullable(rhs) == types.charType
        else { return false }
        return evaluate(op: operation, lhs: lhs, rhs: rhs, rhsApproximated: false, types: types)
            .invalidCharArithmetic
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
                operation: op,
                lhs: operand(lhs, types: types),
                rhs: operand(rhs, types: types),
                rhsApproximated: rhsApproximated
            )
        ))
    }
}
