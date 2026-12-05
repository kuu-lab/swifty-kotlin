#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct VirtualFunctionReferenceLeanTests {
    @Test
    func runtimeBackedListAddPrecedesEnumAndVirtualCandidates() throws {
        var facts = validFacts()
        facts.ownerKind = .enumClass
        facts.ownerIsSyntheticOrImported = true
        facts.isAddMember = true
        facts.hasSingleValueParameter = true
        facts.returnsBoolean = true
        facts.runtimeBackedListMemberAvailable = true
        facts.enumDispatchHelperAvailable = true
        facts.virtualDispatchAvailable = true
        #expect(plan(facts) == .runtimeBackedList)
    }

    @Test
    func runtimeBackedListRouteRequiresBooleanSingleArgumentAdd() throws {
        var base = validFacts()
        base.ownerKind = .enumClass
        base.runtimeBackedListMemberAvailable = true
        base.enumDispatchHelperAvailable = true
        var nonAddMember = base
        nonAddMember.hasSingleValueParameter = true
        nonAddMember.returnsBoolean = true
        var indexedAdd = base
        indexedAdd.isAddMember = true
        indexedAdd.returnsBoolean = true
        var nonBooleanAdd = base
        nonBooleanAdd.isAddMember = true
        nonBooleanAdd.hasSingleValueParameter = true
        let ineligibleRuntimeShapes = [nonAddMember, indexedAdd, nonBooleanAdd]
        #expect(ineligibleRuntimeShapes.allSatisfy { plan($0) == .enumEntryDispatch })
    }

    @Test
    func enumEntryHelperPrecedesOrdinaryVirtualDispatch() throws {
        var facts = validFacts()
        facts.ownerKind = .enumClass
        facts.enumDispatchHelperAvailable = true
        #expect(plan(facts) == .enumEntryDispatch)
    }

    @Test
    func ordinaryVirtualDispatchIsTheFallback() throws {
        var facts = validFacts()
        facts.enumDispatchHelperAvailable = true
        #expect(plan(facts) == .virtualDispatch)
        facts.virtualDispatchAvailable = false
        #expect(plan(facts) == .ineligible)
    }

    @Test
    func rejectsInvalidThunkShapesAndRestrictedOwners() throws {
        var invalid: [VirtualFunctionReferenceFacts] = []
        var facts = validFacts()
        facts.targetIsFunction = false
        invalid.append(facts)
        facts = validFacts()
        facts.hasSignature = false
        invalid.append(facts)
        facts = validFacts()
        facts.contextFree = false
        invalid.append(facts)
        facts = validFacts()
        facts.hasNoExtensionReceiver = false
        invalid.append(facts)
        facts = validFacts()
        facts.hasOwnerReceiverType = false
        invalid.append(facts)
        facts = validFacts()
        facts.ownerKind = .none
        invalid.append(facts)
        facts = validFacts()
        facts.ownerKind = .other
        invalid.append(facts)
        facts = validFacts()
        facts.parameterCountMatches = false
        invalid.append(facts)
        facts = validFacts()
        facts.ownerIsSyntheticOrImported = true
        invalid.append(facts)
        #expect(invalid.allSatisfy { plan($0) == .ineligible })
    }

    private func plan(
        _ facts: VirtualFunctionReferenceFacts
    ) -> LeanParser.VirtualFunctionReferencePlan? {
        LeanParser.virtualFunctionReferencePlan(facts)
    }

    private func validFacts() -> VirtualFunctionReferenceFacts {
        VirtualFunctionReferenceFacts(
            targetIsFunction: true,
            hasSignature: true,
            contextFree: true,
            hasNoExtensionReceiver: true,
            hasOwnerReceiverType: true,
            ownerKind: .classType,
            parameterCountMatches: true,
            ownerIsSyntheticOrImported: false,
            isAddMember: false,
            hasSingleValueParameter: false,
            returnsBoolean: false,
            runtimeBackedListMemberAvailable: false,
            enumDispatchHelperAvailable: false,
            virtualDispatchAvailable: true
        )
    }
}
#endif
