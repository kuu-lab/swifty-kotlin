import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let externalCalleeNamesScalarBinding: ExternalCalleeNamesScalar? = {
        ExternalCalleeNamesScalar(resolve: resolveFeatureSymbol)
    }()

    static func externalCalleePrimitiveAlias(kind: UInt8, hasValidResolvedSymbol: UInt8) -> UInt8? {
        externalCalleeNamesScalarBinding?.call(
            ExternalCalleeNamesInput(kind: kind, hasValidResolvedSymbol: hasValidResolvedSymbol)
        )?.alias
    }
}
