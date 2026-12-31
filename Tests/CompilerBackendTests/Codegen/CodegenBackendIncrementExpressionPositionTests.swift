@testable import CompilerCore
import Foundation
import Testing

#if canImport(Testing)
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

extension CodegenBackendIncrementExpressionPositionTests {
    @Test
    func capturesAddressBeforeReadingAndPreservesIncrementDecrementResults() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Scripts/diff_cases/ast_incdec_evaluation_order.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "IncrementDecrementEvaluationOrder",
            expected: "",
            includeStdlib: false
        )
    }
}
