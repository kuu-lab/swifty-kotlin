import Foundation

extension LeanParser {
    private static let listGroupingRewriteScalarBinding: ListGroupingRewriteScalar? = {
        ListGroupingRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func listGroupingRewritePlan(_ input: ListGroupingRewriteInput) -> ListGroupingRewriteResult? {
        listGroupingRewriteScalarBinding?.call(input)
    }
}
