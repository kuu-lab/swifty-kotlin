set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.VirtualDispatch

structure DirectFacts where
  unownedExtension : Bool := false
  privateMember : Bool := false
  rangeReceiver : Bool := false
  rangeOwner : Bool := false
  jobCompletion : Bool := false
  opaqueCoroutineReceiver : Bool := false

def isDirect (facts : DirectFacts) : Bool :=
  facts.unownedExtension || facts.privateMember || facts.rangeReceiver || facts.rangeOwner ||
    (facts.jobCompletion && facts.opaqueCoroutineReceiver)

theorem rangeReceiver_isDirect (facts : DirectFacts) :
    isDirect { facts with rangeReceiver := true } = true := by
  simp [isDirect]

theorem opaqueJobCompletion_isDirect (facts : DirectFacts) :
    isDirect { facts with jobCompletion := true, opaqueCoroutineReceiver := true } = true := by
  simp [isDirect]

inductive OwnerKind where
  | other
  | nominalClass
  | interface
  | property

inductive OwnerRoute where
  | direct
  | vtable
  | itable
  | extensionAccessor
  deriving DecidableEq

def ownerRoute (owner : OwnerKind) (memberExtension : Bool) (facts : DirectFacts) : OwnerRoute :=
  if isDirect facts then .direct else
    match owner with
    | .nominalClass => .vtable
    | .interface => .itable
    | .property => if memberExtension then .extensionAccessor else .direct
    | .other => .direct

theorem opaqueJobCompletion_bypassesItable (memberExtension : Bool) (facts : DirectFacts) :
    ownerRoute .interface memberExtension
      { facts with jobCompletion := true, opaqueCoroutineReceiver := true } = .direct := by
  simp [ownerRoute, opaqueJobCompletion_isDirect]

structure VtableFacts where
  extensionAccessor : Bool := false
  anyRuntimeBridge : Bool := false
  internalMember : Bool := false
  finalMember : Bool := false
  virtualMemberFlag : Bool := false
  ownerHasSubtypes : Bool := false
  ownerAbstract : Bool := false
  ownerOpen : Bool := false

def usesVtable (facts : VtableFacts) : Bool :=
  if facts.extensionAccessor then
    facts.ownerAbstract || facts.ownerHasSubtypes
  else
    !facts.anyRuntimeBridge &&
      (!facts.internalMember || (!facts.finalMember && facts.virtualMemberFlag)) &&
      (facts.ownerHasSubtypes || facts.ownerAbstract || facts.ownerOpen)

theorem anyRuntimeBridge_isDirect (facts : VtableFacts) :
    usesVtable { facts with extensionAccessor := false, anyRuntimeBridge := true } = false := by
  simp [usesVtable]

inductive InterfaceReceiver where
  | unsupported
  | nominalClass
  | interfaceOrTypeParam
  | matchingIntersection

inductive ItableRoute where
  | direct
  | registeredSlot
  | zeroSlot
  | dynamic
  | receiverLayout
  deriving DecidableEq

inductive ReceiverLayout where
  | unqueried
  | missing
  | available (synthetic : Bool) (hasInterfaceSlot : Bool)

structure ClassReceiverFacts where
  layout : ReceiverLayout := .unqueried
  hasSubtypes : Bool := false
  abstractMember : Bool := false

def itableRoute (receiver : InterfaceReceiver) (facts : ClassReceiverFacts) : ItableRoute :=
  match receiver with
  | .unsupported => .direct
  | .interfaceOrTypeParam | .matchingIntersection => .dynamic
  | .nominalClass =>
    if !(facts.hasSubtypes || facts.abstractMember) then .direct
    else match facts.layout with
    | .unqueried => .receiverLayout
    | .missing => .direct
    | .available synthetic hasInterfaceSlot =>
      if synthetic then .dynamic
      else if hasInterfaceSlot then .registeredSlot
      else if facts.hasSubtypes then .zeroSlot
      else .direct

theorem syntheticClass_usesDynamic (facts : ClassReceiverFacts)
    (eligible : facts.hasSubtypes || facts.abstractMember) :
    itableRoute .nominalClass { facts with layout := .available true false } = .dynamic := by
  simp [itableRoute, eligible]

theorem classWithoutLayout_isDirect (facts : ClassReceiverFacts) :
    itableRoute .nominalClass { facts with layout := .missing } = .direct := by
  cases facts
  simp [itableRoute]

theorem concreteLeaf_bypassesLayout (layout : ReceiverLayout) :
    itableRoute .nominalClass { layout := layout } = .direct := rfl

end ParserProofs.VirtualDispatch
end

section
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
end
