import Foundation

extension LeanParser {
    private static let thrownChannelPlanScalarBinding: ThrownChannelPlanScalar? = {
        ThrownChannelPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func thrownSlotPlan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> UInt8? {
        thrownChannelPlanScalarBinding?.call(ThrownChannelPlanInput(
            hasSlot: hasSlot ? 1 : 0, hasResult: hasResult ? 1 : 0, hasCopyTarget: hasCopyTarget ? 1 : 0
        ))?.planCode
    }
}
