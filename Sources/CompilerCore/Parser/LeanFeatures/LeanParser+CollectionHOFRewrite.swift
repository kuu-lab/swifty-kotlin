import Foundation

extension LeanParser {
    private static let collectionHOFRewriteScalarBinding: CollectionHOFRewriteScalar? = {
        CollectionHOFRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func collectionHOFRewritePlan(_ input: CollectionHOFRewriteInput) -> CollectionHOFRewriteResult? {
        collectionHOFRewriteScalarBinding?.call(input)
    }
}
