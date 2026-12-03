import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let projectionSubtypeScalarBinding: ProjectionSubtypeScalar? = {
        ProjectionSubtypeScalar(resolve: resolveFeatureSymbol)
    }()

    static func projectionSubtypeDecision(lhs: UInt8, rhs: UInt8, oracleForward: UInt8, oracleBackward: UInt8) -> UInt8? {
        projectionSubtypeScalarBinding?.call(ProjectionSubtypeInput(lhs: lhs, rhs: rhs, oracleForward: oracleForward, oracleBackward: oracleBackward))?.tag
    }
}
