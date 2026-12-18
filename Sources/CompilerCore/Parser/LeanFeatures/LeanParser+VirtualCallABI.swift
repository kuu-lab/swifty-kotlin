import Foundation

extension LeanParser {
    private static let virtualCallABIScalarBinding: VirtualCallABIScalar? = {
        VirtualCallABIScalar(resolve: resolveFeatureSymbol)
    }()

    static func virtualCallABIDecision(
        _ evidence: LeanVirtualCallABIPlanner.Evidence
    ) -> LeanVirtualCallABIPlanner.Decision? {
        guard let output = virtualCallABIScalarBinding?.call(VirtualCallABIInput(
            typeLoweringAvailable: evidence.typeLoweringAvailable,
            dispatchIsVTable: evidence.dispatchIsVTable,
            getterArityOne: evidence.getterArityOne,
            declaredPropertyAggregateResult: evidence.declaredPropertyAggregateResult,
            declaredFunctionAggregateResult: evidence.declaredFunctionAggregateResult,
            callSiteResultIsAggregate: evidence.callSiteResultIsAggregate,
            receiverThrowableMessageSlotMatches: evidence.receiverThrowableMessageSlotMatches,
            symbolThrowableMessageSlotMatches: evidence.symbolThrowableMessageSlotMatches,
            receiverAnyToStringSlotMatches: evidence.receiverAnyToStringSlotMatches,
            symbolIsAnyToString: evidence.symbolIsAnyToString,
            ownerAnyToStringSlotMatches: evidence.ownerAnyToStringSlotMatches
        )) else {
            return nil
        }
        return LeanVirtualCallABIPlanner.Decision(
            declaredAggregateResult: output.declaredAggregateResult,
            isThrowableMessageVirtualGetter: output.isThrowableMessageVirtualGetter,
            isAnyToStringRawABISlot: output.isAnyToStringRawABISlot,
            returnsAggregate: output.returnsAggregate
        )
    }
}
