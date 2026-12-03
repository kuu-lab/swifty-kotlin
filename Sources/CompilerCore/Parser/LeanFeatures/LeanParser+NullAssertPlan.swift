import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let nullAssertPlanScalarBinding: NullAssertPlanScalar? = {
        NullAssertPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func nullAssertDecision(
        probeCannotBeNull: UInt8, hasMessage: UInt8, hasPrimitiveUnbox: UInt8, hasValueClassUnbox: UInt8
    ) -> NullAssertPlanResult? {
        nullAssertPlanScalarBinding?.call(
            NullAssertPlanInput(
                probeCannotBeNull: probeCannotBeNull, hasMessage: hasMessage,
                hasPrimitiveUnbox: hasPrimitiveUnbox, hasValueClassUnbox: hasValueClassUnbox
            )
        )
    }
}
