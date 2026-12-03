import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let glbDecisionScalarBinding: GlbDecisionScalar? = {
        GlbDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func glbSelection(isEmpty: UInt8, allEqual: UInt8, containsNothing: UInt8, containsNullableNothing: UInt8, nullableNothingSubsumesAll: UInt8) -> UInt8? {
        glbDecisionScalarBinding?.call(GlbDecisionInput(isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing, containsNullableNothing: containsNullableNothing, nullableNothingSubsumesAll: nullableNothingSubsumesAll))?.tag
    }
}
