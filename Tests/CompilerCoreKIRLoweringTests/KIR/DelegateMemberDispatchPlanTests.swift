@testable import CompilerCore
import Testing

@Suite
struct DelegateMemberDispatchPlanTests {
    @Test(arguments: [false, true], [false, true])
    func preservesRouteAndOperandOrder(
        knownInterfaceSlot: Bool,
        hasDispatchReceiver: Bool
    ) {
        for resolution in DelegateMemberDispatchPlan.Resolution.allCases {
            let plan = LeanParser.delegateMemberDispatchPlan(
                knownInterfaceSlot: knownInterfaceSlot,
                hasDispatchReceiver: hasDispatchReceiver,
                resolution: resolution
            )
            if knownInterfaceSlot || resolution == .virtual {
                #expect(plan.route == (knownInterfaceSlot ? .knownInterfaceSlot : .resolvedVirtual))
                #expect(plan.usesDispatchReceiver == hasDispatchReceiver)
                #expect(plan.argumentGroups == (hasDispatchReceiver ? [.delegateReceiver, .extraArguments] : [.extraArguments]))
            } else if resolution == .pending {
                #expect(plan.route == .resolveVirtual)
                #expect(!plan.usesDispatchReceiver)
                #expect(plan.argumentGroups.isEmpty)
            } else {
                #expect(plan.route == .direct)
                #expect(!plan.usesDispatchReceiver)
                let receivers: [DelegateMemberDispatchPlan.ArgumentGroup] =
                    hasDispatchReceiver ? [.dispatchReceiver, .delegateReceiver] : [.delegateReceiver]
                #expect(plan.argumentGroups == [.captures] + receivers + [.extraArguments])
            }
        }
    }
}
