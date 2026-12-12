enum LeanMemberWriteApproximation {
    enum Bound: UInt8 {
        case lower = 0
        case upper = 1

        var functionInput: Bound {
            Bound(rawValue: decision(.functionInput, bound: self))!
        }
    }

    enum ArgumentPlan: UInt8 {
        case lower = 0
        case upper = 1
        case compareBounds = 2
        case keep = 3
    }

    enum InvariantResult: UInt8 {
        case exact = 0
        case out = 1
        case `in` = 2
        case nothing = 3
        case nullableAny = 4
    }

    enum CycleResult: UInt8 {
        case nothing = 0
        case nullableAny = 1
    }

    enum BoundSource: UInt8 {
        case argument = 0
        case declared = 1
        case nothing = 2
    }

    private enum Operation: UInt8 {
        case receiverBounds = 0
        case functionInput = 1
        case argument = 2
        case invariant = 3
        case cycle = 4
    }

    private enum BoundRelation: UInt8 {
        case equal = 0
        case lowerIsBottom = 1
        case different = 2
    }

    private static let binding = MemberWriteApproximationScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func receiverBounds(for argument: TypeArg) -> (BoundSource, BoundSource) {
        let sources = decision(.receiverBounds, first: projectionTag(of: argument))
        return (BoundSource(rawValue: sources & 3)!, BoundSource(rawValue: sources >> 2)!)
    }

    static func argumentPlan(
        _ argument: TypeArg, declaration: TypeVariance, bound: Bound
    ) -> ArgumentPlan {
        let tag: UInt8
        switch declaration {
        case .invariant: tag = 0
        case .out: tag = 1
        case .in: tag = 2
        }
        return ArgumentPlan(rawValue: decision(
            .argument, bound: bound, first: projectionTag(of: argument), second: tag
        ))!
    }

    static func resolveInvariant(
        bound: Bound, low: TypeID, high: TypeID, canProject: Bool, types: TypeSystem
    ) -> InvariantResult {
        let relation: BoundRelation
        if low == high {
            relation = .equal
        } else if low == types.nothingType || low == types.nullableNothingType {
            relation = .lowerIsBottom
        } else {
            relation = .different
        }
        return InvariantResult(rawValue: decision(
            .invariant, bound: bound, first: relation.rawValue, second: canProject ? 1 : 0
        ))!
    }

    static func resolveCycle(bound: Bound) -> CycleResult {
        CycleResult(rawValue: decision(.cycle, bound: bound))!
    }

    private static func projectionTag(of argument: TypeArg) -> UInt8 {
        switch argument {
        case .invariant: 0
        case .out: 1
        case .in: 2
        case .star: 3
        }
    }

    private static func decision(
        _ operation: Operation, bound: Bound = .lower, first: UInt8 = 0, second: UInt8 = 0
    ) -> UInt8 {
        guard let result = binding?.call(MemberWriteApproximationInput(
            operation: operation.rawValue, bound: bound.rawValue, first: first, second: second
        )) else {
            preconditionFailure("Missing Lean member write approximation")
        }
        return result.action
    }
}
