extension LeanParser {
    private static let defaultFieldInitializerScalarBinding = KIRDefaultFieldInitializerScalar(
        resolve: resolveFeatureSymbol
    )

    static func isDefaultFieldValue(_ input: KIRDefaultFieldInitializerInput) -> Bool? {
        defaultFieldInitializerScalarBinding?.call(input).map { $0.shouldOmit != 0 }
    }
}
