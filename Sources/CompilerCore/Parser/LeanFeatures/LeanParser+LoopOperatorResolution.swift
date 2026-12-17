extension LeanParser {
    enum LoopOperatorLookupStep: UInt8 {
        case direct
        case memberExtension
        case scopedExtension
        case accept
        case stop
    }

    enum LoopOperatorLookupOutcome: UInt8 {
        case noCandidates
        case unresolvedCall
        case resolvedCall
        case receiversExhausted
    }

    enum LoopIteratorReceiverSource: UInt8 {
        case callResult
        case receiverItself
        case missing
    }

    static func isEligibleLoopOperator(
        memberExtension: Bool,
        expectedMemberExtension: Bool,
        isOperator: Bool,
        zeroParameters: Bool,
        synthetic: Bool,
        sourceBacked: Bool,
        excludesUnbackedSynthetic: Bool
    ) -> Bool {
        let result = requireLeanResult(bindings?.scalars.loopOperatorEligibility.call(
            LoopOperatorEligibilityInput(
                memberExtension: memberExtension ? 1 : 0,
                expectedMemberExtension: expectedMemberExtension ? 1 : 0,
                isOperator: isOperator ? 1 : 0,
                zeroParameters: zeroParameters ? 1 : 0,
                synthetic: synthetic ? 1 : 0,
                sourceBacked: sourceBacked ? 1 : 0,
                excludeUnbackedSynthetic: excludesUnbackedSynthetic ? 1 : 0
            )
        ))
        return result.eligible != 0
    }

    static func nextLoopOperatorLookup(
        after step: LoopOperatorLookupStep,
        outcome: LoopOperatorLookupOutcome
    ) -> LoopOperatorLookupStep {
        let result = requireLeanResult(bindings?.scalars.loopOperatorLookup.call(
            LoopOperatorLookupInput(step: step.rawValue, outcome: outcome.rawValue)
        ))
        return requireLeanResult(LoopOperatorLookupStep(rawValue: result.nextStep))
    }

    static func loopIteratorReceiverSource(
        resolvedCall: Bool,
        directIterator: Bool,
        identityExtension: Bool
    ) -> LoopIteratorReceiverSource {
        let result = requireLeanResult(bindings?.scalars.loopIteratorReceiver.call(
            LoopIteratorReceiverInput(
                resolvedCall: resolvedCall ? 1 : 0,
                directIterator: directIterator ? 1 : 0,
                identityExtension: identityExtension ? 1 : 0
            )
        ))
        return requireLeanResult(LoopIteratorReceiverSource(rawValue: result.receiver))
    }
}
