package enum LeanNativeNullableZero {
    private static let binding = NativeNullableZeroScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func preservesZero(
        _ kind: TypeKind?, isEnum: Bool, isCharset: Bool
    ) -> Bool {
        let shape: LeanBindings.Runtime.NativeNullableZero.Shape = switch kind {
        case .primitive(_, .nonNull): .primitive
        case .primitive(_, .nullable): .nullablePrimitive
        case .primitive(_, .platformType): .platformPrimitive
        case .classType: .nominal
        case .unit: .unit
        case .nullableUnit: .nullableUnit
        case .platformUnit: .platformUnit
        default: .other
        }
        let input = NativeNullableZeroInput(shape: shape, isEnum: isEnum, isCharset: isCharset)
        return requireLeanResult(binding?.call(input)).preservesZero
    }
}
