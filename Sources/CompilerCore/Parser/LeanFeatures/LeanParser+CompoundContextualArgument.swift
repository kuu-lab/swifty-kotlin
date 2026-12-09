extension LeanParser {
    struct CompoundContextualGateDecision: Equatable {
        let eligible: Bool
        let shouldRetry: Bool
    }

    /// Runs the fixed-width contextual retry gate through the generated word
    /// ABI. Boolean outputs are validated before they are exposed to Sema.
    static func compoundContextualGate(
        isInferableNestedCall: Bool,
        originalIsError: Bool,
        originalContainsNothing: Bool,
        hasCandidates: Bool,
        originalResolutionClean: Bool
    ) -> CompoundContextualGateDecision? {
        guard let result = runWordBatch([CompoundContextualGateInput(
            isInferableNestedCall: isInferableNestedCall ? 1 : 0,
            originalIsError: originalIsError ? 1 : 0,
            originalContainsNothing: originalContainsNothing ? 1 : 0,
            hasCandidates: hasCandidates ? 1 : 0,
            originalResolutionClean: originalResolutionClean ? 1 : 0
        )])?.first, result.eligible <= 1, result.shouldRetry <= 1 else {
            return nil
        }
        return CompoundContextualGateDecision(
            eligible: result.eligible == 1,
            shouldRetry: result.shouldRetry == 1
        )
    }

    /// Decodes the variable-length expected-type convergence plan. Type IDs are
    /// transported as their UInt32 bit pattern; UInt64.max is the no-type
    /// sentinel and never denotes a valid Kotlin type ID.
    static func compoundContextualExpectedPlan(words: [UInt64]) -> (hasUniqueExpected: Bool, expectedType: TypeID?)? {
        guard let result = runScan(CompoundContextualPlanInput(words: words)),
              result.valid == 1, result.hasUniqueExpected <= 1
        else { return nil }

        if result.hasUniqueExpected == 0 {
            guard result.expectedType == UInt64.max else { return nil }
            return (false, nil)
        }
        guard result.expectedType <= UInt64(UInt32.max) else { return nil }
        let rawValue = Int32(bitPattern: UInt32(result.expectedType))
        guard rawValue >= 0 else { return nil }
        return (true, TypeID(rawValue: rawValue))
    }

    /// Runs the retry-diagnostic restoration rule through the generated word ABI.
    static func compoundContextualDiagnosticRestore(
        retryEmittedError: Bool,
        recoveredIsError: Bool,
        recoveredContainsError: Bool,
        hasRemovedDiagnostics: Bool
    ) -> Bool? {
        guard let result = runWordBatch([CompoundContextualDiagnosticInput(
            retryEmittedError: retryEmittedError ? 1 : 0,
            recoveredIsError: recoveredIsError ? 1 : 0,
            recoveredContainsError: recoveredContainsError ? 1 : 0,
            hasRemovedDiagnostics: hasRemovedDiagnostics ? 1 : 0
        )])?.first, result.restore <= 1 else {
            return nil
        }
        return result.restore == 1
    }
}
