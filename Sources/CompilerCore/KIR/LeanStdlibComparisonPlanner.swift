enum LeanStdlibComparisonPlanner {
    enum Strategy {
        case primitive
        case floatingPoint(String)
        case comparable
        case comparator
    }

    struct Plan {
        let strategy: Strategy
        let predicate: KIRBinaryOp
        let foldFromRight: Bool

        var floatingPointCallee: String? {
            if case let .floatingPoint(callee) = strategy {
                return callee
            }
            return nil
        }
    }

    private static let binding = StdlibComparisonPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func fixed(_ kind: StdlibSpecialCallKind, arity: Int) -> Plan? {
        let tag: UInt8
        switch kind {
        case .maxOfInt: tag = 1
        case .maxOfLong: tag = 2
        case .maxOfDouble: tag = 3
        case .maxOfFloat: tag = 4
        case .maxOfInt3: tag = 5
        case .maxOfLong3: tag = 6
        case .maxOfDouble3: tag = 7
        case .maxOfFloat3: tag = 8
        case .minOfInt: tag = 9
        case .minOfLong: tag = 10
        case .minOfDouble: tag = 11
        case .minOfFloat: tag = 12
        case .minOfByte: tag = 13
        case .minOfShort: tag = 14
        case .minOfInt3: tag = 15
        case .minOfLong3: tag = 16
        case .minOfDouble3: tag = 17
        case .minOfFloat3: tag = 18
        case .minOfByte3: tag = 19
        case .minOfShort3: tag = 20
        default: return nil
        }
        return plan(StdlibComparisonPlanInput(
            fixedKind: tag,
            arity: UInt64(arity),
            extremum: 0,
            firstPrimitive: 0,
            allNumeric: 0,
            hasComparator: 0,
            hasComparableBound: 0,
            hasTypeParameters: 0,
            isVararg: 0
        ))
    }

    static func signature(
        isMin: Bool,
        arity: Int,
        firstParameter: TypeKind?,
        allNumeric: Bool,
        hasComparator: Bool,
        hasComparableBound: Bool,
        hasTypeParameters: Bool,
        isVararg: Bool
    ) -> Plan? {
        let firstPrimitive: UInt8
        switch firstParameter {
        case .primitive(.float, .nonNull): firstPrimitive = 1
        case .primitive(.double, .nonNull): firstPrimitive = 2
        default: firstPrimitive = 0
        }
        return plan(StdlibComparisonPlanInput(
            fixedKind: 0,
            arity: UInt64(arity),
            extremum: isMin ? 2 : 1,
            firstPrimitive: firstPrimitive,
            allNumeric: allNumeric ? 1 : 0,
            hasComparator: hasComparator ? 1 : 0,
            hasComparableBound: hasComparableBound ? 1 : 0,
            hasTypeParameters: hasTypeParameters ? 1 : 0,
            isVararg: isVararg ? 1 : 0
        ))
    }

    private static func plan(_ input: StdlibComparisonPlanInput) -> Plan? {
        let result = requireLeanResult(binding?.call(input))
        let strategy: Strategy
        switch result.strategy {
        case 0: return nil
        case 1: strategy = .primitive
        case 2: strategy = .floatingPoint("kk_min_float")
        case 3: strategy = .floatingPoint("kk_max_float")
        case 4: strategy = .floatingPoint("kk_min_double")
        case 5: strategy = .floatingPoint("kk_max_double")
        case 6: strategy = .comparable
        case 7: strategy = .comparator
        default: preconditionFailure("Invalid stdlib comparison strategy")
        }
        let predicate: KIRBinaryOp
        switch result.predicate {
        case 1: predicate = .lessThan
        case 2: predicate = .greaterThan
        default: preconditionFailure("Invalid stdlib comparison predicate")
        }
        return Plan(strategy: strategy, predicate: predicate, foldFromRight: result.foldFromRight != 0)
    }
}
