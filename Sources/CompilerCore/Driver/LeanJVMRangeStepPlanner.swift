enum LeanJVMRangeStepPlanner {
    enum Progression: Equatable {
        case int
        case long
        case char

        var referenceName: String {
            switch self {
            case .int: "IntProgression"
            case .long: "LongProgression"
            case .char: "CharProgression"
            }
        }

        var stepType: JVMValueType {
            self == .long ? .long : .int
        }
    }

    enum Literal: Equatable {
        case other
        case int(Int64)
        case long(Int64)
    }

    enum ArgumentAction: Equatable {
        case convert
        case intLiteralAsInt
        case intLiteralAsLong
        case longLiteralAsLong
        case intLiteralOutOfRange
        case longLiteralRequiresLong
        case valueRequiresInt
        case valueRequiresLong
    }

    struct Plan: Equatable {
        let progression: Progression
        let argumentAction: ArgumentAction
    }

    static func plan(
        receiverType: JVMValueType?,
        isCharRangeExpr: Bool = false,
        isUnsignedRangeExpr: Bool = false,
        isRangeExpr: Bool = false,
        stepValueType: JVMValueType? = nil,
        literal: Literal
    ) -> Plan? {
        let receiverTypeTag: UInt8
        switch receiverType?.referenceName {
        case "kotlin/ranges/IntRange": receiverTypeTag = 1
        case "kotlin/ranges/IntProgression": receiverTypeTag = 2
        case "kotlin/ranges/LongRange": receiverTypeTag = 3
        case "kotlin/ranges/LongProgression": receiverTypeTag = 4
        case "kotlin/ranges/CharRange": receiverTypeTag = 5
        case "kotlin/ranges/CharProgression": receiverTypeTag = 6
        default: receiverTypeTag = 0
        }

        let literalType: UInt8
        let value: Int64
        switch literal {
        case .other:
            literalType = 0
            value = 0
        case let .int(number):
            literalType = 1
            value = number
        case let .long(number):
            literalType = 2
            value = number
        }

        let stepValueTypeTag: UInt8
        switch stepValueType {
        case .int?: stepValueTypeTag = 1
        case .long?: stepValueTypeTag = 2
        default: stepValueTypeTag = 0
        }

        guard let encoded = LeanParser.jvmRangeStepPlan(JVMRangeStepPlanInput(
            receiverType: receiverTypeTag,
            isCharRangeExpr: isCharRangeExpr ? 1 : 0,
            isUnsignedRangeExpr: isUnsignedRangeExpr ? 1 : 0,
            isRangeExpr: isRangeExpr ? 1 : 0,
            resolvedLong: receiverType == .long ? 1 : 0,
            literalType: literalType,
            valueType: stepValueTypeTag,
            valueBits: UInt64(bitPattern: value)
        )) else { return nil }

        let progression: Progression
        switch encoded & 0x3 {
        case 1: progression = .int
        case 2: progression = .long
        case 3: progression = .char
        default: return nil
        }

        let argumentAction: ArgumentAction
        switch (encoded >> 2) & 0x7 {
        case 0: argumentAction = .convert
        case 1: argumentAction = .intLiteralAsInt
        case 2: argumentAction = .intLiteralAsLong
        case 3: argumentAction = .longLiteralAsLong
        case 4: argumentAction = .intLiteralOutOfRange
        case 5: argumentAction = .longLiteralRequiresLong
        case 6: argumentAction = .valueRequiresInt
        case 7: argumentAction = .valueRequiresLong
        default: return nil
        }
        return Plan(progression: progression, argumentAction: argumentAction)
    }
}
