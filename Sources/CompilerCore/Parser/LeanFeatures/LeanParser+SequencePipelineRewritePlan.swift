import Foundation

extension LeanParser {
    private static let sequencePipelineRewritePlanScalarBinding: SequencePipelineRewritePlanScalar? = {
        SequencePipelineRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequencePipelineRewritePlan(_ input: SequencePipelineRewritePlanInput) -> SequencePipelineRewritePlanResult? {
        sequencePipelineRewritePlanScalarBinding?.call(input)
    }
}
