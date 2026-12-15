enum LeanMemberTransformInference {
    enum Candidate: UInt8 {
        case flatMapSequenceNonNull = 1
        case flatMapIterableNonNull = 2
        case flatMapAny = 3
        case firstNotNullNullableExpected = 4
        case firstNotNullFallback = 5
    }

    enum AttemptAction: UInt8 {
        case accept = 0
        case rollback = 1
    }

    private enum Operation: UInt8 {
        case flatMapCandidates = 0
        case firstNotNullCandidates = 1
        case candidateAttempt = 2
    }

    static func flatMapCandidates(
        expectedUseful: Bool,
        expectedSequence: Bool,
        iterableAvailable: Bool,
        sequenceAvailable: Bool
    ) -> [Candidate] {
        candidatePlan(call(
            operation: .flatMapCandidates,
            expectedUseful: expectedUseful,
            expectedSequence: expectedSequence,
            iterableAvailable: iterableAvailable,
            sequenceAvailable: sequenceAvailable
        ))
    }

    static func firstNotNullCandidates(expectedUseful: Bool) -> [Candidate] {
        candidatePlan(call(operation: .firstNotNullCandidates, expectedUseful: expectedUseful))
    }

    static func attemptAction(emittedError: Bool, isFallback: Bool) -> AttemptAction {
        let result = call(
            operation: .candidateAttempt,
            isFallback: isFallback,
            emittedError: emittedError
        )
        guard let action = AttemptAction(rawValue: UInt8(exactly: result) ?? .max) else {
            preconditionFailure("Lean returned an invalid member transform inference action")
        }
        return action
    }

    private static func candidatePlan(_ word: UInt32) -> [Candidate] {
        guard word != .max else {
            preconditionFailure("Lean returned an invalid member transform candidate plan")
        }
        var candidates: [Candidate] = []
        for slot in 0 ..< 3 {
            let rawValue = UInt8(truncatingIfNeeded: word >> UInt32(slot * 8))
            if rawValue == 0 { break }
            guard let candidate = Candidate(rawValue: rawValue) else {
                preconditionFailure("Lean returned an unknown member transform candidate")
            }
            candidates.append(candidate)
        }
        guard !candidates.isEmpty else {
            preconditionFailure("Lean returned an empty member transform candidate plan")
        }
        return candidates
    }

    private static func call(
        operation: Operation,
        expectedUseful: Bool = false,
        expectedSequence: Bool = false,
        iterableAvailable: Bool = false,
        sequenceAvailable: Bool = false,
        isFallback: Bool = false,
        emittedError: Bool = false
    ) -> UInt32 {
        LeanParser.memberTransformInference(
            operation: operation.rawValue,
            expectedUseful: expectedUseful ? 1 : 0,
            expectedSequence: expectedSequence ? 1 : 0,
            iterableAvailable: iterableAvailable ? 1 : 0,
            sequenceAvailable: sequenceAvailable ? 1 : 0,
            isFallback: isFallback ? 1 : 0,
            emittedError: emittedError ? 1 : 0
        )
    }
}
