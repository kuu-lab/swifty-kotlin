@testable import CompilerCore
import Testing

@Suite
struct BroadcastChannelPropertyGetterDispatchPlannerTests {
    private func plan(
        receiverSymbol: SymbolID? = SymbolID(rawValue: 10),
        ownerKind: LeanBroadcastChannelPropertyGetterDispatchPlanner.OwnerKind = .interface,
        propertyKind: LeanBroadcastChannelPropertyGetterDispatchPlanner.PropertyKind = .property,
        calleeKind: LeanBroadcastChannelPropertyGetterDispatchPlanner.CalleeKind = .property,
        propertyBridge: Bool = true,
        accessorBridge: Bool = false,
        getterSlot: Int? = 4,
        extensionGetter: SymbolID? = SymbolID(rawValue: 20)
    ) -> LeanBroadcastChannelPropertyGetterDispatchPlanner.Plan? {
        LeanBroadcastChannelPropertyGetterDispatchPlanner.plan(
            receiverSymbol: receiverSymbol,
            broadcastChannelSymbol: SymbolID(rawValue: 10),
            ownerKind: ownerKind,
            propertyKind: propertyKind,
            calleeKind: calleeKind,
            propertyHasRuntimeChannelBridge: propertyBridge,
            accessorHasRuntimeChannelBridge: accessorBridge,
            getterSlot: getterSlot,
            extensionGetterSymbol: extensionGetter,
            syntheticGetterSymbol: SymbolID(rawValue: 30),
            interfaceTypeID: -9
        )
    }

    @Test
    func selectsGetterAndDynamicInterfaceSlot() throws {
        let extensionPlan = try #require(plan())
        #expect(extensionPlan.getterSymbol == SymbolID(rawValue: 20))
        #expect(extensionPlan.interfaceTypeID == -9)
        #expect(extensionPlan.methodSlot == 4)

        let syntheticPlan = try #require(plan(extensionGetter: nil))
        #expect(syntheticPlan.getterSymbol == SymbolID(rawValue: 30))
        #expect(syntheticPlan.interfaceTypeID == -9)
        #expect(syntheticPlan.methodSlot == 4)
    }

    @Test
    func rejectsInputsWithoutDispatchEligibility() {
        #expect(plan(receiverSymbol: SymbolID(rawValue: 11)) == nil)
        #expect(plan(ownerKind: .other) == nil)
        #expect(plan(propertyKind: .other) == nil)
        #expect(plan(calleeKind: .setterAccessor) == nil)
        #expect(plan(propertyBridge: false, accessorBridge: false) == nil)
        #expect(plan(getterSlot: nil) == nil)
    }

    @Test
    func acceptsRuntimeBridgeOnGetterAccessor() throws {
        let selected = try #require(plan(
            calleeKind: .getterAccessor,
            propertyBridge: false,
            accessorBridge: true
        ))
        #expect(selected.getterSymbol == SymbolID(rawValue: 20))
    }
}
