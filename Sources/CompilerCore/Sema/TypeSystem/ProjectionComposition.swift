enum TypeProjectionTag: UInt8 {
    case invariant = 0
    case out = 1
    case `in` = 2
    case star = 3

    func substitutionStep(next: Int) -> UInt64 {
        UInt64(next) << 2 | UInt64(rawValue)
    }

    func applying(to type: TypeID?) -> TypeArg {
        switch (self, type) {
        case let (.invariant, type?): .invariant(type)
        case let (.out, type?): .out(type)
        case let (.in, type?): .in(type)
        case (.star, nil): .star
        default: preconditionFailure("Projection and terminal type disagree")
        }
    }
}

extension TypeArg {
    var projectionComponents: (tag: TypeProjectionTag, type: TypeID?) {
        switch self {
        case let .invariant(type): (.invariant, type)
        case let .out(type): (.out, type)
        case let .in(type): (.in, type)
        case .star: (.star, nil)
        }
    }
}

extension TypeSystem {
    private static let projectionCompositionTable = requireLeanResult(LeanParser.projectionCompositionTable())

    func composedProjection(declarationVariance: TypeVariance, useSite: TypeArg) -> Projection {
        let rowShift = switch declarationVariance {
        case .invariant: 0
        case .out: 16
        case .in: 32
        }
        let (tag, type) = useSite.projectionComponents
        let columnShift = Int(tag.rawValue) * 4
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
