import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding. A
    /// missing symbol disables only this planner and leaves the Swift
    /// compatibility decision in place.
    private static let reifiedPatchPlanScalarBinding: ReifiedPatchPlanScalar? = {
        ReifiedPatchPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func reifiedPatchPlanAction(_ input: ReifiedPatchPlanInput) -> UInt8? {
        reifiedPatchPlanScalarBinding?.call(input)?.action
    }
}
