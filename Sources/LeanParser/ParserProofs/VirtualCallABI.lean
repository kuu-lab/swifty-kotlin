namespace ParserProofs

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
  deriving DecidableEq

structure VirtualCallABIDecision where
  declaredAggregateResult : Option Bool
  isThrowableMessageVirtualGetter : Bool
  isAnyToStringRawABISlot : Bool
  returnsAggregate : Bool
  deriving DecidableEq

def virtualCallDeclaredAggregateResult (input : VirtualCallABIInput) : Option Bool :=
  if !input.typeLoweringAvailable then none
  else if input.getterArityOne then
    match input.declaredPropertyAggregateResult with
    | some result => some result
    | none => input.declaredFunctionAggregateResult
  else input.declaredFunctionAggregateResult

def isThrowableMessageVirtualGetter (input : VirtualCallABIInput) : Bool :=
  input.dispatchIsVTable && input.getterArityOne &&
    (input.receiverThrowableMessageSlotMatches || input.symbolThrowableMessageSlotMatches)

def isAnyToStringRawABISlot (input : VirtualCallABIInput) : Bool :=
  input.dispatchIsVTable &&
    (input.receiverAnyToStringSlotMatches || input.symbolIsAnyToString || input.ownerAnyToStringSlotMatches)

def virtualCallReturnsAggregate (input : VirtualCallABIInput) : Bool :=
  input.typeLoweringAvailable && !isThrowableMessageVirtualGetter input &&
    match virtualCallDeclaredAggregateResult input with
    | some result => result
    | none => input.getterArityOne && input.callSiteResultIsAggregate

def decideVirtualCallABI (input : VirtualCallABIInput) : VirtualCallABIDecision :=
  ⟨virtualCallDeclaredAggregateResult input,
    isThrowableMessageVirtualGetter input,
    isAnyToStringRawABISlot input,
    virtualCallReturnsAggregate input⟩

theorem throwableMessageGetterUsesRawReturn (input : VirtualCallABIInput)
    (h : isThrowableMessageVirtualGetter input = true) :
    virtualCallReturnsAggregate input = false := by
  simp [virtualCallReturnsAggregate, h]

theorem aggregateReturnRequiresTypeLowering (input : VirtualCallABIInput)
    (h : virtualCallReturnsAggregate input = true) :
    input.typeLoweringAvailable = true := by
  simp [virtualCallReturnsAggregate] at h
  exact h.1.1

theorem declaredPropertyWinsForGetter (input : VirtualCallABIInput) (result : Bool)
    (h : input.typeLoweringAvailable = true)
    (g : input.getterArityOne = true)
    (p : input.declaredPropertyAggregateResult = some result) :
    virtualCallDeclaredAggregateResult input = some result := by
  simp [virtualCallDeclaredAggregateResult, h, g, p]

theorem nonVTableNeverSelectsAnyToStringRawABI (input : VirtualCallABIInput)
    (h : input.dispatchIsVTable = false) :
    isAnyToStringRawABISlot input = false := by
  simp [isAnyToStringRawABISlot, h]

theorem anyToStringRawABIRequiresVTable (input : VirtualCallABIInput)
    (h : isAnyToStringRawABISlot input = true) :
    input.dispatchIsVTable = true := by
  simp [isAnyToStringRawABISlot] at h
  exact h.1

end ParserProofs
