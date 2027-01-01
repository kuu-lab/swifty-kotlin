import CompilerJVMABI

package enum LeanJVMRangeStepPlanner {
    package enum Progression: Equatable {
        case int, long, char
    }

    package enum ArgumentAction: Equatable {
        case convert, intLiteralAsInt, intLiteralAsLong, longLiteralAsLong
        case intLiteralOutOfRange, longLiteralRequiresLong, valueRequiresInt, valueRequiresLong
    }

    package enum Literal: Equatable {
        case other
        case int(Int64)
        case long(Int64)
    }

    package struct Plan: Equatable {
        package let progression: Progression
        package let argumentAction: ArgumentAction
    }

    package static func plan(
        receiverType: JVMValueType?,
        isCharRangeExpr: Bool = false,
        isUnsignedRangeExpr: Bool = false,
        isRangeExpr: Bool = false,
        stepValueType: JVMValueType? = nil,
        literal: Literal
    ) -> Plan? {
        let receiverTypeTag: LeanBindings.JVMRangeStepPlan.ReceiverType = switch receiverType?.referenceName {
        case "kotlin/ranges/IntRange": .intRange
        case "kotlin/ranges/IntProgression": .intProgression
        case "kotlin/ranges/LongRange": .longRange
        case "kotlin/ranges/LongProgression": .longProgression
        case "kotlin/ranges/CharRange": .charRange
        case "kotlin/ranges/CharProgression": .charProgression
        default: .other
        }

        let literalType: LeanBindings.JVMRangeStepPlan.LiteralType
        let value: Int64
        switch literal {
        case .other:
            literalType = .other
            value = 0
        case let .int(number):
            literalType = .int
            value = number
        case let .long(number):
            literalType = .long
            value = number
        }

        let stepValueTypeTag: LeanBindings.JVMRangeStepPlan.ValueType = switch stepValueType {
        case .int?: .int
        case .long?: .long
        default: .other
        }

        guard let result = LeanParser.jvmRangeStepPlan(JVMRangeStepPlanInput(
            receiverType: receiverTypeTag,
            isCharRangeExpr: isCharRangeExpr,
            isUnsignedRangeExpr: isUnsignedRangeExpr,
            isRangeExpr: isRangeExpr,
            resolvedLong: receiverType == .long,
            literalType: literalType,
            valueType: stepValueTypeTag,
            valueBits: UInt64(bitPattern: value)
        )), let progression = result.progression, let argumentAction = result.argumentAction else { return nil }

        let semanticProgression: Progression = switch progression {
        case .int: .int
        case .long: .long
        case .char: .char
        }
        let semanticAction: ArgumentAction = switch argumentAction {
        case .convert: .convert
        case .intLiteralAsInt: .intLiteralAsInt
        case .intLiteralAsLong: .intLiteralAsLong
        case .longLiteralAsLong: .longLiteralAsLong
        case .intLiteralOutOfRange: .intLiteralOutOfRange
        case .longLiteralRequiresLong: .longLiteralRequiresLong
        case .valueRequiresInt: .valueRequiresInt
        case .valueRequiresLong: .valueRequiresLong
        }
        return Plan(progression: semanticProgression, argumentAction: semanticAction)
    }
}

extension LeanJVMRangeStepPlanner.Progression {
    package var referenceName: String {
        switch self {
        case .int: "IntProgression"
        case .long: "LongProgression"
        case .char: "CharProgression"
        }
    }

    package var stepType: JVMValueType {
        self == .long ? .long : .int
    }
}
