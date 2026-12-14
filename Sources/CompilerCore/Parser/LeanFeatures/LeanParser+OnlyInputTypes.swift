extension LeanParser {
    static func satisfiesOnlyInputTypes(
        required: [(variable: TypeVarID, inferred: TypeID)],
        inputConstraints: [VariableConstraint]
    ) -> Bool? {
        func encode(_ operand: ConstraintOperand) -> UInt64 {
            switch operand {
            case let .type(type):
                return UInt64(UInt32(bitPattern: type.rawValue))
            case let .variable(variable):
                return (1 << 32) | UInt64(UInt32(bitPattern: variable.rawValue))
            }
        }

        var words: [UInt64] = []
        words.reserveCapacity((required.count + inputConstraints.count) * 2)
        for (variable, inferred) in required {
            words.append(UInt64(UInt32(bitPattern: variable.rawValue)))
            words.append(UInt64(UInt32(bitPattern: inferred.rawValue)))
        }
        for constraint in inputConstraints {
            words.append(encode(constraint.left))
            words.append(encode(constraint.right))
        }
        guard let result = runScan(OnlyInputTypesInput(words: words, requiredCount: UInt64(required.count))),
              result.valid
        else { return nil }
        return result.accepted
    }
}
