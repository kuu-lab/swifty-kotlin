extension LeanParser {
    private typealias MemberTransformInferenceEntry = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> UInt32

    private static let memberTransformInferenceEntry = featureSymbol(
        "kswiftk_lean_member_transform_inference", as: MemberTransformInferenceEntry.self
    )

    static func memberTransformInference(
        operation: UInt8,
        expectedUseful: UInt8,
        expectedSequence: UInt8,
        iterableAvailable: UInt8,
        sequenceAvailable: UInt8,
        isFallback: UInt8,
        emittedError: UInt8
    ) -> UInt32 {
        guard let decide = memberTransformInferenceEntry else {
            preconditionFailure("Lean member transform inference is unavailable")
        }
        return decide(
            operation,
            expectedUseful,
            expectedSequence,
            iterableAvailable,
            sequenceAvailable,
            isFallback,
            emittedError
        )
    }
}
