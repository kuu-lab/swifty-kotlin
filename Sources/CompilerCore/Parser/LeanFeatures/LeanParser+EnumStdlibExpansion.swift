enum EnumStdlibExpansionTarget: Equatable {
    case companion
    case enumType
}

enum EnumStdlibExpansionPlan: Equatable {
    case none
    case enumValues
    case enumEntries
    case enumValueOf(target: EnumStdlibExpansionTarget)
}

extension LeanParser {
    private static let enumStdlibExpansionBinding = EnumStdlibExpansionScalar(resolve: resolveFeatureSymbol)

    static func enumStdlibExpansionPlan(_ input: EnumStdlibExpansionInput) -> EnumStdlibExpansionPlan {
        let result = requireLeanResult(enumStdlibExpansionBinding?.call(input))
        switch (result.plan, result.target) {
        case (0, 0): return .none
        case (1, 0): return .enumValues
        case (2, 0): return .enumEntries
        case (3, 1): return .enumValueOf(target: .companion)
        case (3, 2): return .enumValueOf(target: .enumType)
        default:
            preconditionFailure("Lean enum stdlib expansion returned an invalid plan")
        }
    }
}
