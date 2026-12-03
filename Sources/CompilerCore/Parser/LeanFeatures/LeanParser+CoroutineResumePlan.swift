import Foundation

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let coroutineResumePlanScalarBinding: CoroutineResumePlanScalar? = {
        CoroutineResumePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func coroutineResumeDecision(
        isFirstBlock: UInt8, hasTransition: UInt8, hasThrownResultSlot: UInt8,
        isMutexAcquisition: UInt8, hasOverrideSlot: UInt8, hasPlanSlot: UInt8
    ) -> CoroutineResumePlanResult? {
        coroutineResumePlanScalarBinding?.call(
            CoroutineResumePlanInput(
                isFirstBlock: isFirstBlock, hasTransition: hasTransition, hasThrownResultSlot: hasThrownResultSlot,
                isMutexAcquisition: isMutexAcquisition, hasOverrideSlot: hasOverrideSlot, hasPlanSlot: hasPlanSlot
            )
        )
    }
}
