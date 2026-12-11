import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let sequenceProvenanceResolutionScalarBinding: SequenceProvenanceResolutionScalar? = {
        SequenceProvenanceResolutionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let sequenceRepresentationDecisionScalarBinding: SequenceRepresentationDecisionScalar? = {
        SequenceRepresentationDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Clear a contradictory `RuntimeSequenceBox` / source-object provenance
    /// pair from a raw `ClassificationFacts` mask, mirroring
    /// `ParserProofs.SequenceProvenanceFacts.resolveProvenance`. Masks without
    /// the clashing pair are returned unchanged.
    static func resolveSequenceProvenanceFacts(_ facts: UInt32) -> UInt32? {
        sequenceProvenanceResolutionScalarBinding?.call(
            SequenceProvenanceResolutionInput(facts: facts)
        )?.resolvedFacts
    }

    /// The runtime representation a raw `ClassificationFacts` mask commits
    /// to, mirroring `ParserProofs.SequenceProvenanceFacts.representation`.
    /// The ABI tags are runtimeBox 0, sourceObject 1, notSequence 2, unknown 3.
    static func sequenceRepresentationDecision(
        of facts: UInt32
    ) -> CollectionLiteralLoweringSupport.SequenceRuntimeRepresentation? {
        guard let tag = sequenceRepresentationDecisionScalarBinding?.call(
            SequenceRepresentationDecisionInput(facts: facts)
        )?.representation else { return nil }
        switch tag {
        case 0: return .runtimeBox
        case 1: return .sourceObject
        case 2: return .notSequence
        case 3: return .unknown
        default: return nil
        }
    }
}
