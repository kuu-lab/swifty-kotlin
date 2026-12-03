import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let nominalAlignmentScalarBinding: NominalAlignmentScalar? = {
        NominalAlignmentScalar(resolve: resolveFeatureSymbol)
    }()

    static func nominalAlignmentDecision(nullabilityOk: UInt8, sameSymbol: UInt8, reachable: UInt8) -> UInt8? {
        nominalAlignmentScalarBinding?.call(NominalAlignmentInput(nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable))?.tag
    }
}
