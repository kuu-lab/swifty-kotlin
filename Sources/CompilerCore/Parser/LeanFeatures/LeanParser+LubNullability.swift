import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let lubNullabilityScalarBinding: LubNullabilityScalar? = {
        LubNullabilityScalar(resolve: resolveFeatureSymbol)
    }()

    static func lubNullabilityDecision(anyMarked: UInt8, anyCapable: UInt8, baseCapable: UInt8) -> UInt8? {
        lubNullabilityScalarBinding?.call(LubNullabilityInput(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable))?.tag
    }
}
