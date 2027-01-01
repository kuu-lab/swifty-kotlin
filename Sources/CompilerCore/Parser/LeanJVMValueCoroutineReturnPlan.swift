package enum JVMValueCoroutineReturnPlan: Equatable {
    case preserve, markerThenUnbox, markerThenNullThenUnbox

    private static let binding = JVMValueCoroutineReturnPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func authoritative(isAbstract: Bool, initialBoxNullable: Bool?) -> Self {
        let input = JVMValueCoroutineReturnPlanInput(
            isAbstract: isAbstract,
            initialBoxNullable: initialBoxNullable
        )
        switch requireLeanResult(binding?.call(input)?.plan) {
        case .preserve: return .preserve
        case .markerThenUnbox: return .markerThenUnbox
        case .markerThenNullThenUnbox: return .markerThenNullThenUnbox
        }
    }
}
