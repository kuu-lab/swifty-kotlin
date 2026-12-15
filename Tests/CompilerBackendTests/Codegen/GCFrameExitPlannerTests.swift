@testable import CompilerCore
import Testing

@Suite
struct GCFrameExitPlannerTests {
    @Test(arguments: [
        (handoffReturn: false, exceptional: true),
        (handoffReturn: true, exceptional: false),
    ])
    func leanPlanPreservesFrameExitOrder(arguments: (handoffReturn: Bool, exceptional: Bool)) throws {
        let plan = try #require(LeanGCFrameExitPlanner.plan(
            rootFrameInstalled: true,
            handoffReturn: arguments.handoffReturn,
            exceptional: arguments.exceptional
        ))

        #expect(plan.rootFrameExitCount == 1)
        #expect(plan.handoffPendingRoot == arguments.handoffReturn)
        #expect(plan.events == [.frameLeave, .shadowPop, .stackTraceExit, .returnValue])
    }
}
