import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let captureVarianceScalarBinding: CaptureVarianceScalar? = {
        CaptureVarianceScalar(resolve: resolveFeatureSymbol)
    }()

    static func captureVarianceComposition(outer: UInt8, inner: UInt8) -> UInt8? {
        captureVarianceScalarBinding?.call(CaptureVarianceInput(outer: outer, inner: inner))?.tag
    }
}
