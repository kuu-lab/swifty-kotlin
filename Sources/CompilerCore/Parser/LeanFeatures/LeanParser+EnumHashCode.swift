extension LeanParser {
    private static let enumHashCodeBinding = EnumHashCodeScalar(resolve: resolveFeatureSymbol)

    static func shouldEmitEnumHashCode(_ input: EnumHashCodeInput) -> Bool {
        requireLeanResult(enumHashCodeBinding?.call(input)).emit == 1
    }
}
