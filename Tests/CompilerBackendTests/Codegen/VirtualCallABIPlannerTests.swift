@testable import CompilerCore
import Testing

@Suite
struct VirtualCallABIPlannerTests {
    @Test
    func declaredMethodSignatureSelectsAggregateABI() {
        let decision = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: true,
            getterArityOne: false,
            declaredFunctionAggregateResult: true
        ))
        #expect(decision.declaredAggregateResult == true)
        #expect(decision.returnsAggregate)
    }

    @Test
    func declaredGetterSignatureOverridesCallSiteType() {
        let decision = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: true,
            getterArityOne: true,
            declaredPropertyAggregateResult: false,
            declaredFunctionAggregateResult: true,
            callSiteResultIsAggregate: true
        ))
        #expect(decision.declaredAggregateResult == false)
        #expect(!decision.returnsAggregate)
    }

    @Test
    func getterUsesAggregateCallSiteAsUnknownDeclarationFallback() {
        let decision = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: true,
            getterArityOne: true,
            callSiteResultIsAggregate: true
        ))
        #expect(decision.declaredAggregateResult == nil)
        #expect(decision.returnsAggregate)
    }

    @Test
    func throwableMessageGetterKeepsRawReturnABI() {
        let decision = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: true,
            getterArityOne: true,
            declaredPropertyAggregateResult: true,
            callSiteResultIsAggregate: true,
            receiverThrowableMessageSlotMatches: true
        ))
        #expect(decision.isThrowableMessageVirtualGetter)
        #expect(!decision.returnsAggregate)
    }

    @Test
    func anyToStringSlotUsesRawABIOnlyForVTableDispatch() {
        let vtable = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: true,
            getterArityOne: false,
            receiverAnyToStringSlotMatches: true
        ))
        let itable = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: true,
            dispatchIsVTable: false,
            getterArityOne: false,
            symbolIsAnyToString: true
        ))
        #expect(vtable.isAnyToStringRawABISlot)
        #expect(!itable.isAnyToStringRawABISlot)
    }

    @Test
    func unavailableTypeLoweringSuppressesAggregateReturn() {
        let decision = LeanVirtualCallABIPlanner.decide(.init(
            typeLoweringAvailable: false,
            dispatchIsVTable: true,
            getterArityOne: true,
            declaredPropertyAggregateResult: true,
            callSiteResultIsAggregate: true
        ))
        #expect(decision.declaredAggregateResult == nil)
        #expect(!decision.returnsAggregate)
    }
}
