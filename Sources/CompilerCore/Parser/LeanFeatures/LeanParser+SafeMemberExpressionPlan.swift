import Foundation

extension LeanParser {
    private static let safeMemberExpressionPlanScalarBinding: SafeMemberExpressionPlanScalar? = {
        SafeMemberExpressionPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func safeMemberExpressionPlan(_ input: SafeMemberExpressionPlanInput) -> SafeMemberExpressionPlanResult? {
        safeMemberExpressionPlanScalarBinding?.call(input)
    }
}
