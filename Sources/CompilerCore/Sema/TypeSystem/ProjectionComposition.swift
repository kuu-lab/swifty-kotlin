extension TypeSystem {
    private static let projectionCompositionTable = requireLeanResult(LeanParser.projectionCompositionTable())

    func composedProjection(declarationVariance: TypeVariance, useSite: TypeArg) -> Projection {
        let rowShift = switch declarationVariance {
        case .invariant: 0
        case .out: 16
        case .in: 32
        }
        let (columnShift, type): (Int, TypeID?) = switch useSite {
        case let .invariant(type): (0, type)
        case let .out(type): (4, type)
        case let .in(type): (8, type)
        case .star: (12, nil)
        }
        let kind = (Self.projectionCompositionTable >> (rowShift + columnShift)) & 0xf
        return switch (kind, type) {
        case let (0, type?): .invariant(type)
        case let (1, type?): .out(type)
        case let (2, type?): .in(type)
        case (3, _): .star
        default: .invalid
        }
    }
}
