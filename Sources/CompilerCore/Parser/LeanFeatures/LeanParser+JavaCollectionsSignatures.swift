extension LeanParser {
    enum JavaCollectionsSignaturePosition: UInt8 {
        case parameter = 0
        case result = 1
    }

    private static let javaCollectionsSignatureBinding = JavaCollectionsSignatureProjectionScalar(
        resolve: resolveFeatureSymbol
    )

    static func javaCollectionsSignatureUsesPlatformType(
        methodName: String,
        position: JavaCollectionsSignaturePosition,
        variance: TypeVariance,
        argumentKind: TypeKind
    ) -> Bool {
        let method: UInt8 = switch methodName {
        case "unmodifiableList": 1
        case "unmodifiableSet": 2
        case "unmodifiableMap": 3
        case "newSetFromMap": 4
        default: 0
        }
        let varianceCode: UInt8 = switch variance {
        case .invariant: 0
        case .out: 1
        case .in: 2
        }
        let kind: UInt8 = switch argumentKind {
        case .typeParam: 1
        case .primitive(.boolean, _): 2
        default: 0
        }
        let decision = requireLeanResult(javaCollectionsSignatureBinding?.call(
            JavaCollectionsSignatureProjectionInput(
                method: method,
                position: position.rawValue,
                variance: varianceCode,
                kind: kind
            )
        ))
        return decision.platform != 0
    }
}
