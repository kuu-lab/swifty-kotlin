import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let subtypeDecompositionScalarBinding: SubtypeDecompositionScalar? = {
        SubtypeDecompositionScalar(resolve: resolveFeatureSymbol)
    }()

    static func subtypeDecompositionDecision(rightIsNullable: UInt8, shape: UInt8) -> UInt8? {
        subtypeDecompositionScalarBinding?.call(SubtypeDecompositionInput(rightIsNullable: rightIsNullable, shape: shape))?.tag
    }
}
