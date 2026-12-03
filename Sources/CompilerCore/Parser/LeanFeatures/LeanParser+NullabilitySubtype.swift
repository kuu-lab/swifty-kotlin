import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let nullabilitySubtypeScalarBinding: NullabilitySubtypeScalar? = {
        NullabilitySubtypeScalar(resolve: resolveFeatureSymbol)
    }()

    static func nullabilitySubtypeDecision(lhs: UInt8, rhs: UInt8) -> UInt8? {
        nullabilitySubtypeScalarBinding?.call(NullabilitySubtypeInput(lhs: lhs, rhs: rhs))?.tag
    }
}
