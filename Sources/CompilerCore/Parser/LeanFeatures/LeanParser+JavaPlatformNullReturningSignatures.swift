extension LeanParser {
    private enum JavaPlatformNullTypeKind: UInt8 {
        case other = 0
        case typeParameter = 1
        case classType = 2
        case stringOrAny = 3

        init(_ kind: TypeKind) {
            switch kind {
            case .typeParam: self = .typeParameter
            case .classType: self = .classType
            case .stringStruct, .any: self = .stringOrAny
            default: self = .other
            }
        }
    }

    enum JavaPlatformNullReturnAdjustment: UInt8 {
        case keep = 0
        case makePlatform = 1
        case makePlatformWithArguments = 2
    }

    private static let javaPlatformNullReturnBinding = JavaPlatformNullReturnScalar(resolve: resolveFeatureSymbol)
    private static let javaPlatformNullArgumentBinding = JavaPlatformNullArgumentScalar(resolve: resolveFeatureSymbol)

    static func javaPlatformNullReturnAdjustment(
        kind: TypeKind,
        nullable: Bool,
        isClassParameter: Bool
    ) -> JavaPlatformNullReturnAdjustment {
        let input = JavaPlatformNullReturnInput(
            kind: JavaPlatformNullTypeKind(kind).rawValue,
            nullable: nullable ? 1 : 0,
            isClassParameter: isClassParameter ? 1 : 0
        )
        guard let result = javaPlatformNullReturnBinding?.call(input),
              let adjustment = JavaPlatformNullReturnAdjustment(rawValue: result.adjustment)
        else { preconditionFailure("Lean did not return a valid Java platform return adjustment") }
        return adjustment
    }

    static func javaPlatformNullArgumentAdjustment(kind: TypeKind) -> Bool {
        let input = JavaPlatformNullArgumentInput(kind: JavaPlatformNullTypeKind(kind).rawValue)
        switch javaPlatformNullArgumentBinding?.call(input)?.makePlatform {
        case 0?: return false
        case 1?: return true
        default: preconditionFailure("Lean did not return a valid Java platform argument adjustment")
        }
    }
}
