import Foundation

extension LeanParser {
    /// Runs the generated typed scan binding for JVM sequence-builder name
    /// resolution. The two-word result is `(status, interned name bits)`.
    static func jvmSequenceBuilderResolution(
        words: [UInt64],
        requiresResolvedLibraryCalls: Bool,
        hasName: Bool,
        localShadowed: Bool,
        kotlin: UInt64,
        sequences: UInt64,
        sequenceName: UInt64,
        iteratorName: UInt64
    ) -> JVMSequenceBuilderResolutionResult? {
        runScan(JVMSequenceBuilderResolutionInput(
            words: words,
            requiresResolvedLibraryCalls: requiresResolvedLibraryCalls,
            hasName: hasName,
            localShadowed: localShadowed,
            kotlin: kotlin,
            sequences: sequences,
            sequenceName: sequenceName,
            iteratorName: iteratorName
        ))
    }
}
