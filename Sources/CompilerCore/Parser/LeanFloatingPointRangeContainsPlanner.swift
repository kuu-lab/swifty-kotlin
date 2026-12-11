import Foundation

public enum LeanFloatingPointRangeContainsPlanner {
    public enum Plan: Equatable, Sendable {
        /// `x in a..b` / `x in a..<b` on a Float range with a Double operand.
        /// The JVM `in` intrinsic compares the promoted bounds
        /// (`a.toDouble() <= x && x <= b.toDouble()`), so the operand keeps its
        /// full Double precision at the boundary — a `value.toFloat()`
        /// membership check rounds edge Doubles onto the bound and disagrees.
        case promoteFloatBounds(endExclusive: Bool)
        case truncateValueToFloat
        case floatDirect
        case doubleDirect
    }

    public struct Input: Equatable, Sendable {
        public var elementType: TypeID?
        public var valueType: TypeID
        public var floatType: TypeID
        public var doubleType: TypeID
        public var rangeOperator: BinaryOp?

        public init(
            elementType: TypeID?,
            valueType: TypeID,
            floatType: TypeID,
            doubleType: TypeID,
            rangeOperator: BinaryOp?
        ) {
            self.elementType = elementType
            self.valueType = valueType
            self.floatType = floatType
            self.doubleType = doubleType
            self.rangeOperator = rangeOperator
        }
    }

    public struct Decision: Equatable, Sendable {
        public let plan: Plan?

        public init(plan: Plan?) {
            self.plan = plan
        }
    }

    private static func typeWord(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue))
    }

    public static func decision(_ input: Input) -> Decision? {
        let elementType = input.elementType
        guard let result = LeanParser.floatingPointRangeContainsDecision(
            FloatingPointRangeContainsInput(
                hasElementType: elementType != nil,
                elementType: elementType.map(typeWord) ?? 0,
                valueType: typeWord(input.valueType),
                floatType: typeWord(input.floatType),
                doubleType: typeWord(input.doubleType),
                rangeOperator: input.rangeOperator?.leanCode ?? 0
            )
        ) else { return nil }

        switch result.plan {
        case 0:
            return Decision(plan: nil)
        case 1:
            return Decision(plan: .floatDirect)
        case 2:
            return Decision(plan: .truncateValueToFloat)
        case 3:
            return Decision(plan: .doubleDirect)
        case 4:
            return Decision(plan: .promoteFloatBounds(endExclusive: false))
        case 5:
            return Decision(plan: .promoteFloatBounds(endExclusive: true))
        default:
            return nil
        }
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }

    public static func authoritativePlan(_ input: Input) -> Plan? {
        authoritativeDecision(input).plan
    }
}
