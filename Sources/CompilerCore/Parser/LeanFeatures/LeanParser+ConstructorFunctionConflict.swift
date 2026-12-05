extension LeanParser {
    enum ConstructorFunctionComparison: UInt8 {
        case excluded = 0
        case constructor = 1
        case source = 2
        case sourceThenJVMErased = 3

        func matches(source: () -> Bool, jvmErased: () -> Bool) -> Bool {
            switch self {
            case .excluded, .constructor: false
            case .source: source()
            case .sourceThenJVMErased: source() || jvmErased()
            }
        }
    }

    static func constructorFunctionComparison(
        _ input: ConstructorFunctionConflictInput
    ) -> ConstructorFunctionComparison? {
        guard let result = constructorFunctionConflictBinding?.call(input) else { return nil }
        return ConstructorFunctionComparison(rawValue: result.comparison)
    }

    private static let constructorFunctionConflictBinding =
        ConstructorFunctionConflictScalar(resolve: resolveFeatureSymbol)
}
