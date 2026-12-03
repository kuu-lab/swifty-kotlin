import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let substituteNullabilityScalarBinding: SubstituteNullabilityScalar? = {
        SubstituteNullabilityScalar(resolve: resolveFeatureSymbol)
    }()

    static func substituteNullabilityDecision(hasCapture: UInt8, hasEntry: UInt8, nullability: UInt8, concreteNullable: UInt8) -> UInt8? {
        substituteNullabilityScalarBinding?.call(SubstituteNullabilityInput(hasCapture: hasCapture, hasEntry: hasEntry, nullability: nullability, concreteNullable: concreteNullable))?.outcome
    }
}
