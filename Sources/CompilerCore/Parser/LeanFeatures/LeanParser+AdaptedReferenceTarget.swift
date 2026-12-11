extension LeanParser {
    static func adaptedReferenceTarget(
        _ input: AdaptedReferenceTargetInput
    ) -> AdaptedReferenceTargetResult? {
        runWordBatch([input])?.first
    }
}
