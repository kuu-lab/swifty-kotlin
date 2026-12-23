namespace ParserProofs

inductive PropertyReferenceGetterRoute where
  | virtualThunk
  | sourceGetter
  | externalGetter
  | missing
  deriving DecidableEq, Repr

structure PropertyReferenceGetterInput where
  cachedVirtualThunk : UInt8
  virtualGetterAvailable : UInt8
  sourceGetterAvailable : UInt8
  externalGetterAvailable : UInt8

def selectPropertyReferenceGetter (input : PropertyReferenceGetterInput) : PropertyReferenceGetterRoute :=
  if input.cachedVirtualThunk != 0 then .virtualThunk
  else if input.virtualGetterAvailable != 0 then .virtualThunk
  else if input.sourceGetterAvailable != 0 then .sourceGetter
  else if input.externalGetterAvailable != 0 then .externalGetter
  else .missing

theorem cached_virtual_thunk_has_priority (input : PropertyReferenceGetterInput)
    (h : (input.cachedVirtualThunk != 0) = true) :
    selectPropertyReferenceGetter input = .virtualThunk := by
  simp [selectPropertyReferenceGetter, h]

theorem virtual_getter_has_priority (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .virtualThunk := by
  simp [selectPropertyReferenceGetter, hc, hv]

theorem source_getter_precedes_external (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .sourceGetter := by
  simp [selectPropertyReferenceGetter, hc, hv, hs]

theorem external_getter_is_selected_when_available (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = false)
    (he : (input.externalGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .externalGetter := by
  simp [selectPropertyReferenceGetter, hc, hv, hs, he]

theorem missing_getter_is_selected_when_no_candidate (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = false)
    (he : (input.externalGetterAvailable != 0) = false) :
    selectPropertyReferenceGetter input = .missing := by
  simp [selectPropertyReferenceGetter, hc, hv, hs, he]

end ParserProofs

namespace ParserProofs

inductive PropertyReferenceReceiverSource where
  | none
  | parameter
  | capture
  deriving DecidableEq, Repr

inductive PropertyReferenceDelegateSource where
  | null
  | memberField
  | enumAccessor
  | globalStorage
  deriving DecidableEq, Repr

structure PropertyReferenceGetDelegateInput where
  receiverArity : Nat
  hasParameterReceiver : Bool
  hasCapturedReceiver : Bool
  hasDelegateStorage : Bool
  ownerKind : Nat
  hasMemberStorageOffset : Bool
  hasStorageName : Bool
  deriving DecidableEq, Repr

structure PropertyReferenceGetDelegatePlan where
  receiverSource : PropertyReferenceReceiverSource
  delegateSource : PropertyReferenceDelegateSource
  deriving DecidableEq, Repr

def propertyReferenceReceiverSource (input : PropertyReferenceGetDelegateInput) : PropertyReferenceReceiverSource :=
  if input.receiverArity > 0 && input.hasParameterReceiver then
    .parameter
  else if input.receiverArity == 0 && input.hasCapturedReceiver then
    .capture
  else
    .none

def propertyReferenceHasReceiver (input : PropertyReferenceGetDelegateInput) : Bool :=
  match propertyReferenceReceiverSource input with
  | .none => false
  | _ => true

def propertyReferenceIsMemberOwner (input : PropertyReferenceGetDelegateInput) : Bool :=
  input.ownerKind == 1 || input.ownerKind == 2

def propertyReferenceDelegateSource (input : PropertyReferenceGetDelegateInput) : PropertyReferenceDelegateSource :=
  if !input.hasDelegateStorage then
    .null
  else if propertyReferenceIsMemberOwner input && input.hasMemberStorageOffset && propertyReferenceHasReceiver input then
    .memberField
  else if input.ownerKind == 3 && input.hasStorageName && propertyReferenceHasReceiver input then
    .enumAccessor
  else
    .globalStorage

def propertyReferenceGetDelegatePlan (input : PropertyReferenceGetDelegateInput) : PropertyReferenceGetDelegatePlan :=
  { receiverSource := propertyReferenceReceiverSource input
    delegateSource := propertyReferenceDelegateSource input }

def encodePropertyReferenceGetDelegatePlan (plan : PropertyReferenceGetDelegatePlan) : UInt8 :=
  let receiverCode := match plan.receiverSource with
    | .none => 0
    | .parameter => 1
    | .capture => 2
  let delegateCode := match plan.delegateSource with
    | .null => 0
    | .memberField => 1
    | .enumAccessor => 2
    | .globalStorage => 3
  UInt8.ofNat (receiverCode + delegateCode * 4)

theorem non_delegated_property_has_no_delegate (input : PropertyReferenceGetDelegateInput)
    (h : input.hasDelegateStorage = false) :
    (propertyReferenceGetDelegatePlan input).delegateSource = .null := by
  simp [propertyReferenceGetDelegatePlan, propertyReferenceDelegateSource, h]

theorem member_delegate_uses_instance_storage (input : PropertyReferenceGetDelegateInput)
    (hStorage : input.hasDelegateStorage = true)
    (hOwner : propertyReferenceIsMemberOwner input = true)
    (hOffset : input.hasMemberStorageOffset = true)
    (hReceiver : propertyReferenceHasReceiver input = true) :
    (propertyReferenceGetDelegatePlan input).delegateSource = .memberField := by
  simp [propertyReferenceGetDelegatePlan, propertyReferenceDelegateSource, hStorage, hOwner, hOffset, hReceiver]

theorem top_level_delegate_uses_global_storage (input : PropertyReferenceGetDelegateInput)
    (hStorage : input.hasDelegateStorage = true)
    (hNoReceiver : propertyReferenceHasReceiver input = false)
    (hNoMemberOffset : input.hasMemberStorageOffset = false) :
    (propertyReferenceGetDelegatePlan input).delegateSource = .globalStorage := by
  simp [propertyReferenceGetDelegatePlan, propertyReferenceDelegateSource, hStorage, hNoReceiver, hNoMemberOffset]

end ParserProofs
