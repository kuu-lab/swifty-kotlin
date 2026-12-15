extension LeanParser {
    private static let constPropertyHeaderBinding = ConstPropertyHeaderScalar(resolve: resolveFeatureSymbol)
    private static let constPropertyPositionBinding = ConstPropertyPositionScalar(resolve: resolveFeatureSymbol)

    static func constPropertyHeader(
        isVar: Bool,
        hasGetter: Bool,
        hasInitializer: Bool,
        annotatedType: TypeKind?
    ) -> ConstPropertyHeaderResult {
        let annotation: LeanBindings.ConstPropertyValidation.AnnotationKind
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
            isVar: isVar,
            hasGetter: hasGetter,
            hasInitializer: hasInitializer,
            annotation: annotation,
            isNonNull: isNonNull
        )) else {
            preconditionFailure("Lean const property header validation is unavailable")
        }
        return result
    }

    static func constPropertyPosition(
        site: DeclarationPositionValidator.OwnerSite,
        isVar: Bool
    ) -> ConstPropertyPositionResult {
        let owner: LeanBindings.ConstPropertyValidation.OwnerSite = switch site {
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
            site: owner,
            isVar: isVar
        )) else {
            preconditionFailure("Lean const property position validation is unavailable")
        }
        return result
    }
}
