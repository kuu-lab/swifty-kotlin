import Foundation

extension LeanParser {
    private static let sequenceAsSequenceDecisionScalarBinding: SequenceAsSequenceDecisionScalar? = {
        SequenceAsSequenceDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceAsSequenceDecision(
        _ input: SequenceAsSequenceDecisionInput
    ) -> SequenceAsSequenceDecisionResult? {
        sequenceAsSequenceDecisionScalarBinding?.call(input)
    }
}
