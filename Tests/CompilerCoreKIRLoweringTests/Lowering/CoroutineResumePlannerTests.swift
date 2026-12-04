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

    @Test
    func dispatcherEntryRequiresFirstBlockOrTransition() throws {
        func decision(first: Bool, transition: Bool) throws -> LeanCoroutineResumePlanner.Decision {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: first,
                hasTransition: transition,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: false,
                hasPlanSlot: false
            )))
        }
        #expect(try decision(first: true, transition: false).needsDispatcherEntry)
        #expect(try decision(first: false, transition: true).needsDispatcherEntry)
        #expect(try !decision(first: false, transition: false).needsDispatcherEntry)
    }

    @Test
    func exceptionRouteFollowsThrownSlotPresence() throws {
        func route(hasSlot: Bool) throws -> LeanCoroutineResumePlanner.ExceptionRoute {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: true,
                hasThrownResultSlot: hasSlot,
                isMutexAcquisition: false,
                hasOverrideSlot: false,
                hasPlanSlot: false
            ))).exceptionRoute
        }
        #expect(try route(hasSlot: true) == .copyIntoThrownSlot)
        #expect(try route(hasSlot: false) == .exitContinuationAndRethrow)
    }

    @Test
    func overrideSlotWinsOverPlanSlot() throws {
        func source(override: Bool, plan: Bool) throws -> LeanCoroutineResumePlanner.SlotSource {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: false,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: `override`,
                hasPlanSlot: plan
            ))).slotSource
        }
        #expect(try source(override: true, plan: true) == .override)
        #expect(try source(override: false, plan: true) == .plan)
        #expect(try source(override: false, plan: false) == .none)
    }

    @Test
    func mutexAcquisitionSkipsCancellationCheck() throws {
        func skip(mutex: Bool) throws -> Bool {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: true,
                hasThrownResultSlot: false,
                isMutexAcquisition: mutex,
                hasOverrideSlot: false,
                hasPlanSlot: false
            ))).skipCancellationCheck
        }
        #expect(try skip(mutex: true))
        #expect(try !skip(mutex: false))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = CoroutineResumePlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(CoroutineResumePlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = CoroutineResumePlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(CoroutineResumePlanInput(isFirstBlock: 1, hasTransition: 0, hasThrownResultSlot: 1, isMutexAcquisition: 0, hasOverrideSlot: 0, hasPlanSlot: 0))?.needsDispatcherEntry == 1)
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
