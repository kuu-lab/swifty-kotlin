@testable import CompilerCore
import Testing

@Suite
struct VirtualCallPlannerTests {
    @Test(arguments: [
        (argumentCount: 1, appendThrownChannel: false),
        (argumentCount: 4, appendThrownChannel: true),
    ])
    func vtablePlanPreservesSlotAndPhysicalArguments(
        argumentCount: Int,
        appendThrownChannel: Bool
    ) throws {
        let plan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: argumentCount,
            dispatch: .vtable(slot: 7),
            appendThrownChannel: appendThrownChannel
        ))
        #expect(plan.dispatch == .vtable(slot: 7))
        #expect(plan.argumentPositions == Array(0 ..< argumentCount))
        #expect(plan.thrownChannelPosition == (appendThrownChannel ? argumentCount : nil))
    }

    @Test
    func interfacePlansPreserveBothSlots() throws {
        let staticPlan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: 2,
            dispatch: .itable(interfaceSlot: 4, methodSlot: 5),
            appendThrownChannel: true
        ))
        #expect(staticPlan.dispatch == .itable(interfaceSlot: 4, methodSlot: 5))
        #expect(staticPlan.argumentPositions == [0, 1])

        let dynamicPlan = try #require(LeanVirtualCallPlanner.plan(
            argumentCount: 3,
            dispatch: .itableDynamic(interfaceType: -9, methodSlot: 6),
            appendThrownChannel: false
        ))
        #expect(dynamicPlan.dispatch == .itableDynamic(interfaceType: -9, methodSlot: 6))
        #expect(dynamicPlan.argumentPositions == [0, 1, 2])
        #expect(dynamicPlan.thrownChannelPosition == nil)
    }
}
