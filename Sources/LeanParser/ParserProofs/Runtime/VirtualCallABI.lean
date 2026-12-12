import ParserProofs.VirtualCallABI

namespace ParserProofs.Runtime.VirtualCallABI

structure VirtualCallABIInput where
  typeLoweringAvailable : UInt8
  dispatchIsVTable : UInt8
  getterArityOne : UInt8
  propertyResultKnown : UInt8
  propertyResultIsAggregate : UInt8
  functionResultKnown : UInt8
  functionResultIsAggregate : UInt8
  callSiteResultIsAggregate : UInt8
  receiverThrowableMessageSlotMatches : UInt8
  symbolThrowableMessageSlotMatches : UInt8
  receiverAnyToStringSlotMatches : UInt8
  symbolIsAnyToString : UInt8
  ownerAnyToStringSlotMatches : UInt8

structure VirtualCallABIResult where
  declaredAggregateResult : UInt8
  isThrowableMessageVirtualGetter : UInt8
  isAnyToStringRawABISlot : UInt8
  returnsAggregate : UInt8

private def knownBoolean (known value : UInt8) : Option Bool :=
  if known == 0 then none else some (value != 0)

private def encodeOptionalBoolean (value : Option Bool) : UInt8 :=
  match value with
  | none => 2
  | some false => 0
  | some true => 1

-- @describe scalar
def run (input : VirtualCallABIInput) : VirtualCallABIResult :=
  let decision := ParserProofs.decideVirtualCallABI {
    typeLoweringAvailable := input.typeLoweringAvailable != 0,
    dispatchIsVTable := input.dispatchIsVTable != 0,
    getterArityOne := input.getterArityOne != 0,
    declaredPropertyAggregateResult := knownBoolean input.propertyResultKnown input.propertyResultIsAggregate,
    declaredFunctionAggregateResult := knownBoolean input.functionResultKnown input.functionResultIsAggregate,
    callSiteResultIsAggregate := input.callSiteResultIsAggregate != 0,
    receiverThrowableMessageSlotMatches := input.receiverThrowableMessageSlotMatches != 0,
    symbolThrowableMessageSlotMatches := input.symbolThrowableMessageSlotMatches != 0,
    receiverAnyToStringSlotMatches := input.receiverAnyToStringSlotMatches != 0,
    symbolIsAnyToString := input.symbolIsAnyToString != 0,
    ownerAnyToStringSlotMatches := input.ownerAnyToStringSlotMatches != 0
  }
  {
    declaredAggregateResult := encodeOptionalBoolean decision.declaredAggregateResult,
    isThrowableMessageVirtualGetter := if decision.isThrowableMessageVirtualGetter then 1 else 0,
    isAnyToStringRawABISlot := if decision.isAnyToStringRawABISlot then 1 else 0,
    returnsAggregate := if decision.returnsAggregate then 1 else 0
  }

end ParserProofs.Runtime.VirtualCallABI
