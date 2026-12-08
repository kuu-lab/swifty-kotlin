import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let signatureVarianceScalarBinding: SignatureVarianceScalar? = {
        SignatureVarianceScalar(resolve: resolveFeatureSymbol)
    }()

    static func signatureVarianceScalar(
        kind: UInt8,
        declVariance: UInt8,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool,
        forcedWildcard: Bool
    ) -> UInt8? {
        signatureVarianceScalarBinding?.call(
            SignatureVarianceInput(
                kind: kind,
                declVariance: declVariance,
                parameterPosition: parameterPosition ? 1 : 0,
                suppressed: suppressed ? 1 : 0,
                argumentFinal: argumentFinal ? 1 : 0,
                forcedWildcard: forcedWildcard ? 1 : 0
            )
        )?.tag
    }
}
