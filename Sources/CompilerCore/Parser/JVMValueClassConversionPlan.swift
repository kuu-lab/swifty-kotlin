package enum JVMValueClassConversionPlan {
    case identity
    case box
    case boxWithNullGuard
    case unbox
    case unboxWithNullGuard
    case ordinary

    private static func choice(forWireCode code: UInt8) -> Self? {
        switch code {
        case 0: .identity
        case 1: .box
        case 2: .boxWithNullGuard
        case 3: .unbox
        case 4: .unboxWithNullGuard
        case 5: .ordinary
        default: nil
        }
    }

    private static let binding = JVMValueClassConversionScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func select(source: JVMValueType, target: JVMValueType, sourceHasCarrier: Bool, targetHasCarrier: Bool) -> Self {
        let input = JVMValueClassConversionInput(
            sameType: source == target ? 1 : 0,
            sourceHasCarrier: sourceHasCarrier ? 1 : 0,
            targetHasCarrier: targetHasCarrier ? 1 : 0,
            sourceNullable: source.isNullable ? 1 : 0,
            targetNullable: target.isNullable ? 1 : 0
        )
        return requireLeanResult(binding?.call(input).flatMap { choice(forWireCode: $0.code) })
    }
}
