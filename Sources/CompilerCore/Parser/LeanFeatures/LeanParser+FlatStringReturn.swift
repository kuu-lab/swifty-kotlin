import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let flatStringReturnScalarBinding: FlatStringReturnScalar? = {
        FlatStringReturnScalar(resolve: resolveFeatureSymbol)
    }()

    static func flatStringReturnMode(resultIsAggregate: UInt8, bridgeable: UInt8) -> UInt8? {
        flatStringReturnScalarBinding?.call(FlatStringReturnInput(resultIsAggregate: resultIsAggregate, bridgeable: bridgeable))?.mode
    }
}
