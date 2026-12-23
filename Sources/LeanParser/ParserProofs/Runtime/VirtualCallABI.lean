import ParserProofs.VirtualDispatchPlans

namespace ParserProofs.Runtime.VirtualCallABI

structure VirtualCallABIInput where
  typeLoweringAvailable : Bool
  dispatchIsVTable : Bool
  getterArityOne : Bool
  declaredPropertyAggregateResult : Option Bool
  declaredFunctionAggregateResult : Option Bool
  callSiteResultIsAggregate : Bool
  receiverThrowableMessageSlotMatches : Bool
  symbolThrowableMessageSlotMatches : Bool
  receiverAnyToStringSlotMatches : Bool
  symbolIsAnyToString : Bool
  ownerAnyToStringSlotMatches : Bool

structure VirtualCallABIResult where
  declaredAggregateResult : Option Bool
  isThrowableMessageVirtualGetter : Bool
  isAnyToStringRawABISlot : Bool
  returnsAggregate : Bool

-- @describe scalar
def run (input : VirtualCallABIInput) : VirtualCallABIResult :=
  let decision := ParserProofs.decideVirtualCallABI {
    typeLoweringAvailable := input.typeLoweringAvailable,
    dispatchIsVTable := input.dispatchIsVTable,
    getterArityOne := input.getterArityOne,
    declaredPropertyAggregateResult := input.declaredPropertyAggregateResult,
    declaredFunctionAggregateResult := input.declaredFunctionAggregateResult,
    callSiteResultIsAggregate := input.callSiteResultIsAggregate,
    receiverThrowableMessageSlotMatches := input.receiverThrowableMessageSlotMatches,
    symbolThrowableMessageSlotMatches := input.symbolThrowableMessageSlotMatches,
    receiverAnyToStringSlotMatches := input.receiverAnyToStringSlotMatches,
    symbolIsAnyToString := input.symbolIsAnyToString,
    ownerAnyToStringSlotMatches := input.ownerAnyToStringSlotMatches
  }
  {
    declaredAggregateResult := decision.declaredAggregateResult,
    isThrowableMessageVirtualGetter := decision.isThrowableMessageVirtualGetter,
    isAnyToStringRawABISlot := decision.isAnyToStringRawABISlot,
    returnsAggregate := decision.returnsAggregate
  }

end ParserProofs.Runtime.VirtualCallABI
