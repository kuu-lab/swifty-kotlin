namespace ParserProofs.VirtualFunctionReference

inductive OwnerKind where
  | unavailable
  | classType
  | interfaceType
  | enumClass
  | other
  deriving DecidableEq

structure Facts where
  targetIsFunction : Bool
  hasSignature : Bool
  contextFree : Bool
  hasNoExtensionReceiver : Bool
  hasOwnerReceiverType : Bool
  ownerKind : OwnerKind
  parameterCountMatches : Bool
  ownerIsSyntheticOrImported : Bool
  isAddMember : Bool
  hasSingleValueParameter : Bool
  returnsBoolean : Bool
  runtimeBackedListMemberAvailable : Bool
  enumDispatchHelperAvailable : Bool
  virtualDispatchAvailable : Bool

inductive Plan where
  | ineligible
  | runtimeBackedList
  | enumEntryDispatch
  | virtualDispatch
  deriving DecidableEq

def hasDispatchableOwner : OwnerKind → Bool
  | .classType | .interfaceType | .enumClass => true
  | .unavailable | .other => false

def isEnumOwner : OwnerKind → Bool
  | .enumClass => true
  | .unavailable | .classType | .interfaceType | .other => false

def eligibleShape (facts : Facts) : Bool :=
  facts.targetIsFunction &&
  facts.hasSignature &&
  facts.contextFree &&
  facts.hasNoExtensionReceiver &&
  facts.hasOwnerReceiverType &&
  hasDispatchableOwner facts.ownerKind &&
  facts.parameterCountMatches

def runtimeBackedListAdd (facts : Facts) : Bool :=
  facts.isAddMember &&
  facts.hasSingleValueParameter &&
  facts.returnsBoolean &&
  facts.runtimeBackedListMemberAvailable

def enumDispatchCandidate (facts : Facts) : Bool :=
  isEnumOwner facts.ownerKind && facts.enumDispatchHelperAvailable

def plan (facts : Facts) : Plan :=
  if eligibleShape facts then
    if runtimeBackedListAdd facts then .runtimeBackedList
    else if facts.ownerIsSyntheticOrImported then .ineligible
    else if enumDispatchCandidate facts then .enumEntryDispatch
    else if facts.virtualDispatchAvailable then .virtualDispatch
    else .ineligible
  else
    .ineligible

theorem rejects_invalid_shape (facts : Facts) (h : eligibleShape facts = false) :
    plan facts = .ineligible := by
  simp [plan, h]

theorem runtime_route_precedes_other_candidates (facts : Facts)
    (shape : eligibleShape facts = true)
    (runtime : runtimeBackedListAdd facts = true) :
    plan facts = .runtimeBackedList := by
  simp [plan, shape, runtime]

theorem enum_helper_precedes_virtual_dispatch (facts : Facts)
    (shape : eligibleShape facts = true)
    (runtime : runtimeBackedListAdd facts = false)
    (unrestricted : facts.ownerIsSyntheticOrImported = false)
    (enumRoute : enumDispatchCandidate facts = true) :
    plan facts = .enumEntryDispatch := by
  simp [plan, shape, runtime, unrestricted, enumRoute]

theorem virtual_dispatch_is_fallback (facts : Facts)
    (shape : eligibleShape facts = true)
    (runtime : runtimeBackedListAdd facts = false)
    (unrestricted : facts.ownerIsSyntheticOrImported = false)
    (noEnumRoute : enumDispatchCandidate facts = false)
    (virtual : facts.virtualDispatchAvailable = true) :
    plan facts = .virtualDispatch := by
  simp [plan, shape, runtime, unrestricted, noEnumRoute, virtual]

end ParserProofs.VirtualFunctionReference
