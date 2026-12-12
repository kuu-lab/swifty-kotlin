import Foundation

extension LeanParser {
    private static let virtualCallABIScalarBinding: VirtualCallABIScalar? = {
        VirtualCallABIScalar(resolve: resolveFeatureSymbol)
    }()

    static func virtualCallABIDecision(
        _ evidence: LeanVirtualCallABIPlanner.Evidence
    ) -> LeanVirtualCallABIPlanner.Decision? {
        let propertyResult = evidence.declaredPropertyAggregateResult
        let functionResult = evidence.declaredFunctionAggregateResult
        guard let output = virtualCallABIScalarBinding?.call(VirtualCallABIInput(
            typeLoweringAvailable: evidence.typeLoweringAvailable ? 1 : 0,
            dispatchIsVTable: evidence.dispatchIsVTable ? 1 : 0,
            getterArityOne: evidence.getterArityOne ? 1 : 0,
            propertyResultKnown: propertyResult == nil ? 0 : 1,
            propertyResultIsAggregate: propertyResult == true ? 1 : 0,
            functionResultKnown: functionResult == nil ? 0 : 1,
            functionResultIsAggregate: functionResult == true ? 1 : 0,
            callSiteResultIsAggregate: evidence.callSiteResultIsAggregate ? 1 : 0,
            receiverThrowableMessageSlotMatches: evidence.receiverThrowableMessageSlotMatches ? 1 : 0,
            symbolThrowableMessageSlotMatches: evidence.symbolThrowableMessageSlotMatches ? 1 : 0,
            receiverAnyToStringSlotMatches: evidence.receiverAnyToStringSlotMatches ? 1 : 0,
            symbolIsAnyToString: evidence.symbolIsAnyToString ? 1 : 0,
            ownerAnyToStringSlotMatches: evidence.ownerAnyToStringSlotMatches ? 1 : 0
        )),
            output.declaredAggregateResult <= 2,
            output.isThrowableMessageVirtualGetter <= 1,
            output.isAnyToStringRawABISlot <= 1,
            output.returnsAggregate <= 1
        else {
            return nil
        }
        let declaredAggregateResult: Bool? = switch output.declaredAggregateResult {
        case 0: false
        case 1: true
        default: nil
        }
        return LeanVirtualCallABIPlanner.Decision(
            declaredAggregateResult: declaredAggregateResult,
            isThrowableMessageVirtualGetter: output.isThrowableMessageVirtualGetter == 1,
            isAnyToStringRawABISlot: output.isAnyToStringRawABISlot == 1,
            returnsAggregate: output.returnsAggregate == 1
        )
    }
}
