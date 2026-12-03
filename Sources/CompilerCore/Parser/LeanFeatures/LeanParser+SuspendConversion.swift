import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let suspendConversionScalarBinding: SuspendConversionScalar? = {
        SuspendConversionScalar(resolve: resolveFeatureSymbol)
    }()

    static func suspendConversionDecision(targetIsSuspendFunction: UInt8, kind: UInt8, isSuspend: UInt8, nonNull: UInt8) -> UInt8? {
        suspendConversionScalarBinding?.call(SuspendConversionInput(targetIsSuspendFunction: targetIsSuspendFunction, kind: kind, isSuspend: isSuspend, nonNull: nonNull))?.tag
    }
}
