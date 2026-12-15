struct CoroutineLauncherBlockPlanArgument {
    let isSuspend: Bool
    let hasReceiver: Bool
    let parameterCount: UInt64
    let hasCallableValue: Bool
}

extension LeanParser {
    static func coroutineLauncherBlockPlan(
        qualifiedName: String,
        functionName: String,
        externalLinkName: String?,
        externalLinkLookupComplete: Bool,
        isSyntheticStub: Bool,
        hasBoundScope: Bool,
        receiverFirstMarker: Bool,
        arguments: [CoroutineLauncherBlockPlanArgument]
    ) -> CoroutineLauncherBlockPlanResult {
        let qualifiedNameBytes = qualifiedName.utf8.map(UInt64.init)
        let functionNameBytes = functionName.utf8.map(UInt64.init)
        let externalLinkBytes = (externalLinkName ?? "").utf8.map(UInt64.init)
        let candidateWords = arguments.flatMap { argument in
            [
                UInt64(argument.isSuspend ? 1 : 0),
                UInt64(argument.hasReceiver ? 1 : 0),
                argument.parameterCount,
                UInt64(argument.hasCallableValue ? 1 : 0),
            ]
        }
        let words = qualifiedNameBytes + functionNameBytes + externalLinkBytes + candidateWords
        let input = CoroutineLauncherBlockPlanInput(
            words: words,
            qualifiedNameByteCount: UInt64(qualifiedNameBytes.count),
            functionNameByteCount: UInt64(functionNameBytes.count),
            externalLinkByteCount: UInt64(externalLinkBytes.count),
            candidateCount: UInt64(arguments.count),
            isSyntheticStub: isSyntheticStub,
            hasBoundScope: hasBoundScope,
            receiverFirstMarker: receiverFirstMarker,
            externalLinkLookupComplete: externalLinkLookupComplete
        )
        guard let result = runScan(input) else {
            preconditionFailure("Lean coroutine launcher block plan is unavailable")
        }
        return result
    }
}
