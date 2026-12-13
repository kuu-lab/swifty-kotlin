#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("JVM safe member expression plan")
struct SafeMemberExpressionPlannerTests {
    @Test("primitive receivers bypass null dispatch and reference receivers retain nullable results")
    func receiverAndResultPlan() {
        let primitive = plan(receiverIsPrimitive: true, receiverIsBoxedPrimitive: false)
        #expect(!primitive.usesSafeDispatch)
        #expect(!primitive.restoresPrimitiveReceiver)
        #expect(!primitive.allocatesResultSlot)
        #expect(!primitive.materializesNull)

        let boxed = plan(receiverIsPrimitive: false, receiverIsBoxedPrimitive: true)
        #expect(boxed.usesSafeDispatch)
        #expect(boxed.restoresPrimitiveReceiver)
        #expect(boxed.allocatesResultSlot)
        #expect(boxed.materializesNull)
    }

    @Test("discarded and void Unit results allocate no slot")
    func discardedAndVoidResults() {
        let discarded = plan(receiverIsPrimitive: false, discarded: true)
        #expect(!discarded.allocatesResultSlot)
        #expect(!discarded.materializesNull)

        let voidUnit = plan(receiverIsPrimitive: false, resultIsVoidUnit: true)
        #expect(!voidUnit.allocatesResultSlot)
        #expect(!voidUnit.materializesNull)
    }

    @Test("normal Unit references materialize Unit and terminated branches keep only the null result")
    func unitAndTerminatedBranches() {
        let unit = plan(receiverIsPrimitive: false, resultIsUnitReference: true)
        #expect(unit.allocatesResultSlot)
        #expect(unit.materializesNull)
        #expect(unit.materializesUnitFallback)

        let terminated = plan(receiverIsPrimitive: false, resultIsUnitReference: true, branchCompletesNormally: false)
        #expect(terminated.allocatesResultSlot)
        #expect(terminated.materializesNull)
        #expect(!terminated.materializesUnitFallback)
    }

    private func plan(
        receiverIsPrimitive: Bool,
        receiverIsBoxedPrimitive: Bool = false,
        resultIsVoidUnit: Bool = false,
        resultIsUnitReference: Bool = false,
        discarded: Bool = false,
        branchCompletesNormally: Bool = true
    ) -> LeanSafeMemberExpressionPlanner.Plan {
        LeanSafeMemberExpressionPlanner.authoritativePlan(
            receiverIsPrimitive: receiverIsPrimitive,
            receiverIsBoxedPrimitive: receiverIsBoxedPrimitive,
            resultIsVoidUnit: resultIsVoidUnit,
            resultIsUnitReference: resultIsUnitReference,
            discarded: discarded,
            branchCompletesNormally: branchCompletesNormally
        )
    }
}
#endif
