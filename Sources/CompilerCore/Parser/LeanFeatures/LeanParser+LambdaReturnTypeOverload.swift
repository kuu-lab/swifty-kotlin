extension LeanParser {
    enum LambdaReturnTypeStartAction: UInt8 {
        case resolveContextually = 0
        case ambiguous = 1
        case probe = 2
    }

    enum LambdaReturnTypeProbeAction: UInt8 {
        case resolveOriginal = 0
        case resolveViableContextually = 1
        case ambiguous = 2
        case refine = 3
    }

    enum LambdaReturnTypeRefinementAction {
        case resolveOriginal
        case resolveCandidate(Int)
        case ambiguous([Int])
    }

    enum MappedLambdaReturn: UInt8 {
        case missingFunctionParameter = 0
        case incompatible = 1
        case compatible = 2
    }

    private static let lambdaReturnTypeStartBinding = LambdaReturnTypeStartScalar(resolve: resolveFeatureSymbol)
    private static let lambdaReturnTypeProbeBinding = LambdaReturnTypeProbeScalar(resolve: resolveFeatureSymbol)

    static func lambdaReturnTypeStart(
        blocked: Bool,
        annotated: Bool,
        unresolvedImplicitParameter: Bool,
        inputOnly: Bool,
        functionParameterCount: Int,
        functionArgumentCount: Int
    ) -> LambdaReturnTypeStartAction {
        let result = requireLeanResult(lambdaReturnTypeStartBinding?.call(LambdaReturnTypeStartInput(
            blocked: blocked ? 1 : 0,
            annotated: annotated ? 1 : 0,
            unresolvedImplicitParameter: unresolvedImplicitParameter ? 1 : 0,
            inputOnly: inputOnly ? 1 : 0,
            functionParameterCount: UInt64(functionParameterCount),
            functionArgumentCount: UInt64(functionArgumentCount)
        )))
        return requireLeanResult(LambdaReturnTypeStartAction(rawValue: result.action))
    }

    static func lambdaReturnTypeAfterProbe(
        viableCount: Int,
        literalCount: Int,
        literalIsInputOnly: Bool,
        allExternal: Bool,
        annotated: Bool
    ) -> LambdaReturnTypeProbeAction {
        let result = requireLeanResult(lambdaReturnTypeProbeBinding?.call(LambdaReturnTypeProbeInput(
            viableCount: UInt64(viableCount),
            literalCount: UInt64(literalCount),
            literalIsInputOnly: literalIsInputOnly ? 1 : 0,
            allExternal: allExternal ? 1 : 0,
            annotated: annotated ? 1 : 0
        )))
        return requireLeanResult(LambdaReturnTypeProbeAction(rawValue: result.action))
    }

    static func lambdaReturnTypeRefinement(
        hasFunctionArgument: Bool,
        mappedReturns: [MappedLambdaReturn]
    ) -> LambdaReturnTypeRefinementAction {
        let result = requireLeanResult(runScan(LambdaReturnTypeRefinementInput(
            mappedReturns: mappedReturns.map(\.rawValue),
            hasFunctionArgument: hasFunctionArgument
        ), capacityBoost: mappedReturns.count + 1))
        let indices = result.words.dropFirst().map { index in
            precondition(index < UInt64(mappedReturns.count), "Invalid Lean lambda return candidate index")
            return Int(index)
        }

        switch result.words.first {
        case 0 where indices.isEmpty:
            return .resolveOriginal
        case 1 where indices.count == 1:
            return .resolveCandidate(indices[0])
        case 2 where indices.count > 1:
            return .ambiguous(indices)
        default:
            preconditionFailure("Invalid Lean lambda return refinement plan")
        }
    }
}
