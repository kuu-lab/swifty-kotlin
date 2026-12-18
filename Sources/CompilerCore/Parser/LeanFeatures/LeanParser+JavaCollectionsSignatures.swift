extension LeanParser {
    typealias JavaCollectionsSignaturePosition = LeanBindings.Runtime.JavaCollectionsSignatureProjection.Position

    private static let javaCollectionsSignatureBinding = JavaCollectionsSignatureProjectionScalar(
        resolve: resolveFeatureSymbol
    )

    static func javaCollectionsSignatureUsesPlatformType(
        methodName: String,
        position: JavaCollectionsSignaturePosition,
        variance: TypeVariance,
        argumentKind: TypeKind
    ) -> Bool {
        let method: LeanBindings.Runtime.JavaCollectionsSignatureProjection.ViewMethod? = switch methodName {
        case "unmodifiableList": .unmodifiableList
        case "unmodifiableSet": .unmodifiableSet
        case "unmodifiableMap": .unmodifiableMap
        case "newSetFromMap": .newSetFromMap
        default: nil
        }
        let varianceCode: LeanBindings.Runtime.JavaCollectionsSignatureProjection.Variance = switch variance {
        case .invariant: .invariant
        case .out: .covariant
        case .in: .contravariant
        }
        let kind: LeanBindings.Runtime.JavaCollectionsSignatureProjection.ArgumentKind = switch argumentKind {
        case .typeParam: .typeParameter
        case .primitive(.boolean, _): .boolean
        default: .other
        }
        let decision = requireLeanResult(javaCollectionsSignatureBinding?.call(
            JavaCollectionsSignatureProjectionInput(
                method: method,
                position: position,
                variance: varianceCode,
                kind: kind
            )
        ))
        return decision.platform
    }
}
