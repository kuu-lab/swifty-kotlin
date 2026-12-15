extension LeanParser {
    private enum ConstAnnotation: UInt8 {
        case inferred = 0
        case primitive = 1
        case string = 2
        case other = 3
    }

    private enum ConstOwnerSite: UInt8 {
        case file = 0
        case function = 1
        case object = 2
        case companion = 3
        case otherNominal = 4
    }

    private static let constPropertyHeaderBinding = ConstPropertyHeaderScalar(resolve: resolveFeatureSymbol)
    private static let constPropertyPositionBinding = ConstPropertyPositionScalar(resolve: resolveFeatureSymbol)

    static func constPropertyHeader(
        isVar: Bool,
        hasGetter: Bool,
        hasInitializer: Bool,
        annotatedType: TypeKind?
    ) -> ConstPropertyHeaderResult {
        let annotation: ConstAnnotation
        let isNonNull: Bool
        switch annotatedType {
        case .none:
            (annotation, isNonNull) = (.inferred, false)
        case .some(.primitive(_, let nullability)):
            (annotation, isNonNull) = (.primitive, nullability == .nonNull)
        case .some(.stringStruct(let nullability)):
            (annotation, isNonNull) = (.string, nullability == .nonNull)
        default:
            (annotation, isNonNull) = (.other, false)
        }

        guard let result = constPropertyHeaderBinding?.call(ConstPropertyHeaderInput(
            isVar: isVar ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasInitializer: hasInitializer ? 1 : 0,
            annotation: annotation.rawValue,
            isNonNull: isNonNull ? 1 : 0
        )) else {
            preconditionFailure("Lean const property header validation is unavailable")
        }
        return result
    }

    static func constPropertyPosition(
        site: DeclarationPositionValidator.OwnerSite,
        isVar: Bool
    ) -> ConstPropertyPositionResult {
        let owner: ConstOwnerSite = switch site {
        case .file: .file
        case .function: .function
        case .nominal(let nominal):
            switch nominal.kind {
            case .object: .object
            case .companionObject: .companion
            default: .otherNominal
            }
        }

        guard let result = constPropertyPositionBinding?.call(ConstPropertyPositionInput(
            site: owner.rawValue,
            isVar: isVar ? 1 : 0
        )) else {
            preconditionFailure("Lean const property position validation is unavailable")
        }
        return result
    }
}
