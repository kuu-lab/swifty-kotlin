extension LeanParser {
    enum DelegateReceiverKind: UInt8, CaseIterable {
        case other = 0
        case nominal = 1
        case typeParameter = 2
        case capturedParameter = 3

        init(_ kind: TypeKind) {
            switch kind {
            case .classType: self = .nominal
            case let .typeParam(parameter):
                self = parameter.capture == nil ? .typeParameter : .capturedParameter
            default: self = .other
            }
        }
    }

    enum DelegateReceiverPlan: UInt8 {
        case reject = 0
        case projectNominal = 1
        case checkUpperBounds = 2
        case checkSubtype = 3
    }

    private static let delegateReceiverProjectionBinding = DelegateReceiverProjectionScalar(
        resolve: resolveFeatureSymbol
    )

    static func delegateReceiverProjectionPlan(
        actualIsNominal: Bool,
        declaredKind: DelegateReceiverKind,
        actualNullability: Nullability,
        declaredNullability: Nullability
    ) -> DelegateReceiverPlan {
        func nullabilityTag(_ nullability: Nullability) -> UInt8 {
            switch nullability {
            case .nonNull: 0
            case .nullable: 1
            case .platformType: 2
            }
        }

        let input = DelegateReceiverProjectionInput(
            actualIsNominal: actualIsNominal ? 1 : 0,
            declaredKind: declaredKind.rawValue,
            actualNullability: nullabilityTag(actualNullability),
            declaredNullability: nullabilityTag(declaredNullability)
        )
        return requireLeanResult(
            delegateReceiverProjectionBinding?.call(input).flatMap { DelegateReceiverPlan(rawValue: $0.tag) }
        )
    }
}
