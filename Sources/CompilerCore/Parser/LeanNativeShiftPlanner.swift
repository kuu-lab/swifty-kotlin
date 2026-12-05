package enum LeanNativeShiftPlanner {
    package enum Builtin: UInt8 {
        case intShl = 0
        case intShr = 1
        case intUshr = 2
        case longShl = 3
        case longShr = 4
        case longUshr = 5
    }

    package enum Opcode: UInt8 {
        case shl = 0
        case ashr = 1
        case lshr = 2
    }

    package enum Extension: UInt8 {
        case unchanged = 0
        case signExtend32 = 1
        case zeroExtend32 = 2
    }

    package struct Plan {
        package let amountMask: UInt64
        package let opcode: Opcode
        package let operandExtension: Extension
        package let resultExtension: Extension
    }

    private static let binding = NativeShiftPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func plan(_ builtin: Builtin) -> Plan {
        let result = requireLeanResult(binding?.call(NativeShiftPlanInput(builtin: builtin.rawValue)))
        return Plan(
            amountMask: UInt64(result.amountMask),
            opcode: requireLeanResult(Opcode(rawValue: result.opcode)),
            operandExtension: requireLeanResult(Extension(rawValue: result.operandExtension)),
            resultExtension: requireLeanResult(Extension(rawValue: result.resultExtension))
        )
    }
}
