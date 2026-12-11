extension LeanParser {
    private static let toCollectionRewritePlanScalarBinding: ToCollectionRewritePlanScalar? = {
        ToCollectionRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func toCollectionRewritePlan(_ input: ToCollectionRewritePlanInput) -> UInt8? {
        guard let result = toCollectionRewritePlanScalarBinding?.call(input) else { return nil }
        return result.plan
    }
}
