@testable import CompilerCore

#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendIncrementExpressionPositionTests {
    @Test
    func testOperatorCallPlanMatchesArgumentLayoutAndDispatch() {
        for hasReceiver in [false, true] {
            for omitted in [false, true] {
                for external in [false, true] {
                    for externalStub in [false, true] {
                        let plan = LeanIncrementDecrementCallPlanner.plan(
                            hasDispatchReceiver: hasReceiver,
                            hasOmittedDefaults: omitted,
                            hasExternalCallee: external,
                            hasExternalStub: externalStub
                        )
                        let usesStub = omitted && (!external || externalStub)
                        let groups: [LeanIncrementDecrementCallPlanner.ArgumentGroup] = [.captures]
                            + (hasReceiver ? [.dispatchReceiver] : [])
                            + [.target, .context, .normalized, .reified]
                            + (usesStub ? [.defaultMasks] : [])
                        #expect(plan.arguments == groups)
                        #expect(plan.virtualUsesDispatchReceiver == hasReceiver)
                        #expect(plan.usesDefaultStub == usesStub)
                        #expect(plan.ordinaryDispatches == (usesStub ? [] : [.runtimeCollection, .virtual, .direct]))
                    }
                }
            }
        }
    }
}
#endif
