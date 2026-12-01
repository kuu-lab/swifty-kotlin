@testable import CompilerCore
import Testing

@Suite
struct GCFrameExitPlannerTests {
    @Test(arguments: [
        (rootFrameInstalled: false, handoffReturn: false, exceptional: false),
        (rootFrameInstalled: false, handoffReturn: true, exceptional: true),
        (rootFrameInstalled: true, handoffReturn: false, exceptional: true),
        (rootFrameInstalled: true, handoffReturn: true, exceptional: false),
    ])
    func leanPlanPreservesFrameExitOrder(
        arguments: (rootFrameInstalled: Bool, handoffReturn: Bool, exceptional: Bool)
    ) throws {
        let plan = try #require(LeanGCFrameExitPlanner.plan(
            rootFrameInstalled: arguments.rootFrameInstalled,
            handoffReturn: arguments.handoffReturn,
            exceptional: arguments.exceptional
        ))

        #expect(plan.rootFrameExitCount == (arguments.rootFrameInstalled ? 1 : 0))
        #expect(plan.handoffPendingRoot == arguments.handoffReturn)
        let expectedEvents: [LeanGCFrameExitPlanner.Event] = arguments.rootFrameInstalled
            ? [.frameLeave, .shadowPop, .stackTraceExit, .returnValue]
            : [.shadowPop, .stackTraceExit, .returnValue]
        #expect(plan.events == expectedEvents)
        #expect(plan.events.filter { $0 == .frameLeave }.count == plan.rootFrameExitCount)
    }
}
