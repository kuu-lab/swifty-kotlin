import Testing

@testable import CompilerCore

@Suite
struct CoroutineResumePlannerTests {
    private static func inputFromFlags(_ flags: UInt64) -> LeanCoroutineResumePlanner.Input {
        .init(
            isFirstBlock: flags & 1 != 0,
            hasTransition: flags & 2 != 0,
            hasThrownResultSlot: flags & 4 != 0,
            isMutexAcquisition: flags & 8 != 0,
            hasOverrideSlot: flags & 16 != 0,
            hasPlanSlot: flags & 32 != 0
        )
    }

    @Test
    func leanDecisionMatchesLegacyFallbackForEveryInputCombination() throws {
        for flags in UInt64(0)..<UInt64(64) {
            let input = Self.inputFromFlags(flags)
            let lean = try #require(LeanCoroutineResumePlanner.decision(input))
            let fallback = LeanCoroutineResumePlanner.fallbackDecision(input)
            #expect(lean == fallback)
        }
    }
}

private extension LeanCoroutineResumePlanner {
    static func fallbackDecision(_ input: Input) -> Decision {
        Decision(
            needsDispatcherEntry: input.isFirstBlock || input.hasTransition,
            exceptionRoute: input.hasThrownResultSlot ? .copyIntoThrownSlot : .exitContinuationAndRethrow,
            skipCancellationCheck: input.isMutexAcquisition,
            slotSource: input.hasOverrideSlot ? .override : (input.hasPlanSlot ? .plan : .none)
        )
    }
}
