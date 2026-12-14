#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Sequence plus/minus rewrite planner")
struct SequencePlusMinusPlannerTests {
    private typealias Planner = LeanSequencePlusMinusRewritePlanner

    @Test("Untracked receivers are not rewritten and never track results")
    func untrackedReceiverIsNotApplicable() {
        let plan = Planner.decide(
            operation: .plus, receiverIsTracked: false, argument: .element, hasResult: true
        )
        #expect(plan.action == .notApplicable)
        #expect(!plan.tracksSequenceResult)
    }

    @Test("Tracked plus and minus overloads select expected rewrite actions and result tracking")
    func trackedOverloadsSelectExpectedActionsAndTracking() {
        let plusCollection = Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .list, hasResult: true
        )
        #expect(plusCollection.action == .plusCollection)
        #expect(plusCollection.tracksSequenceResult)

        let plusElement = Planner.decide(
            operation: .plusElement, receiverIsTracked: true, argument: .sequence, hasResult: false
        )
        #expect(plusElement.action == .plusElement)
        #expect(!plusElement.tracksSequenceResult)

        let minusCollection = Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .array, hasResult: true
        )
        #expect(minusCollection.action == .preserveSourceCall)
        #expect(!minusCollection.tracksSequenceResult)

        let minusElement = Planner.decide(
            operation: .minusElement, receiverIsTracked: true, argument: .element, hasResult: true
        )
        #expect(minusElement.action == .minusElement)
        #expect(minusElement.tracksSequenceResult)
    }

    @Test("Set collection calls fall back while Map inputs stay elements")
    func setAndMapOverloadsRemainDistinct() {
        #expect(Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .set, hasResult: true
        ).action == .preserveSourceCall)
        #expect(Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .set, hasResult: true
        ).action == .preserveSourceCall)
        #expect(Planner.decide(
            operation: .plus, receiverIsTracked: true, argument: .map, hasResult: true
        ).action == .plusSingleElement)
        #expect(Planner.decide(
            operation: .minus, receiverIsTracked: true, argument: .map, hasResult: true
        ).action == .minusElement)
    }
}
#endif
