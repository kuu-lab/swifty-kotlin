import Std.Data.HashSet.Basic

section

/- Original module: VirtualDispatchPlans. -/

section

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

end

section

namespace ParserProofs

def firstTrueFrom (row : List Bool) (start : Nat) : Option Nat :=
  match row with
  | [] => none
  | true :: _ => some start
  | false :: rest => firstTrueFrom rest (start + 1)

def firstTrueIndex (row : List Bool) : Option Nat := firstTrueFrom row 0

theorem firstTrueFrom_ge_start (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) : o ≥ start := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      exact Nat.le_refl start
    | false =>
      simp [firstTrueFrom] at h
      have := ih (start + 1) h
      omega

theorem firstTrueFrom_valid (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) :
    row.getD (o - start) false = true := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      have hminus : o - start = (o - (start + 1)) + 1 := by omega
      rw [hminus, List.getD_cons_succ]
      exact ih (start + 1) h

theorem firstTrueFrom_prior (row : List Bool) (start o j : Nat)
    (h : firstTrueFrom row start = some o) (hj : j < o - start) :
    row.getD j false = false := by
  induction row generalizing start j with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp at hj
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      cases j with
      | zero => simp
      | succ m =>
        have hminus : o - start = (o - (start + 1)) + 1 := by omega
        rw [List.getD_cons_succ]
        exact ih (start + 1) m h (by omega)

theorem firstTrueFrom_some_of_exists (row : List Bool) (start : Nat)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueFrom row start).isSome := by
  induction row generalizing start with
  | nil =>
    obtain ⟨k, hk⟩ := hsome
    simp at hk
  | cons head rest ih =>
    cases head with
    | true => simp [firstTrueFrom]
    | false =>
      have hrest : ∃ k, rest.getD k false = true := by
        obtain ⟨k, hk⟩ := hsome
        cases k with
        | zero => simp at hk
        | succ m =>
          refine ⟨m, ?_⟩
          rw [List.getD_cons_succ] at hk
          exact hk
      simp [firstTrueFrom]
      exact ih (start + 1) hrest

def selectOwners (matrix : List (List Bool)) : List (Option Nat) :=
  matrix.map firstTrueIndex

theorem firstTrueIndex_valid (row : List Bool) (o : Nat)
    (h : firstTrueIndex row = some o) : row.getD o false = true := by
  have hv := firstTrueFrom_valid row 0 o h
  simpa [firstTrueIndex] using hv

theorem firstTrueIndex_prior (row : List Bool) (o j : Nat)
    (h : firstTrueIndex row = some o) (hj : j < o) :
    row.getD j false = false := by
  have hp := firstTrueFrom_prior row 0 o j h (by simp [firstTrueIndex] at h; omega)
  simpa using hp

theorem firstTrueIndex_some_of_exists (row : List Bool)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueIndex row).isSome :=
  firstTrueFrom_some_of_exists row 0 hsome

end ParserProofs

end

end

section

/- Original module: VirtualDispatchToFunction. -/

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

end

section

/- Original module: ErasedVirtualReceiver. -/

set_option warningAsError true

namespace ParserProofs.ErasedVirtualReceiver

inductive Node where
  | other
  | nonNullAny
  | parameter (symbol : Nat) (reified nullable : Bool) (bound nullableBound : Nat)
  deriving Repr, DecidableEq

inductive Receiver where
  | single (index : Nat)
  | intersection (indices : List Nat)

def selectParameter (nodeAt : Nat → Option Node) : Receiver → Option Nat
  | .single index =>
    match nodeAt index with
    | some (.parameter _ false _ _ _) => some index
    | _ => none
  | .intersection [left, right] =>
    match nodeAt left, nodeAt right with
    | some (.parameter _ false _ _ _), some .nonNullAny => some left
    | some .nonNullAny, some (.parameter _ false _ _ _) => some right
    | _, _ => none
  | .intersection _ => none

def followBounds (nodeAt : Nat → Option Node) :
    Nat → Std.HashSet Nat → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, visited, index =>
    match nodeAt index with
    | none => none
    | some (.parameter symbol _ nullable bound nullableBound) =>
      if visited.contains symbol then none
      else followBounds nodeAt fuel (visited.insert symbol) (if nullable then nullableBound else bound)
    | some _ => some index

def erasure (nodeAt : Nat → Option Node) (nodeCount : Nat) (receiver : Receiver) : Option Nat :=
  (selectParameter nodeAt receiver).bind (followBounds nodeAt nodeCount {})

theorem reified_receiver_has_no_erasure (nodeAt : Nat → Option Node) (nodeCount index symbol bound nullableBound : Nat)
    (nullable : Bool) (h : nodeAt index = some (.parameter symbol true nullable bound nullableBound)) :
    erasure nodeAt nodeCount (.single index) = none := by
  simp [erasure, selectParameter, h]

theorem revisiting_a_parameter_has_no_erasure (nodeAt : Nat → Option Node) (fuel index symbol bound nullableBound : Nat)
    (visited : Std.HashSet Nat) (reified nullable : Bool)
    (node : nodeAt index = some (.parameter symbol reified nullable bound nullableBound))
    (seen : visited.contains symbol = true) :
    followBounds nodeAt (fuel + 1) visited index = none := by
  simp [followBounds, node, seen]

def needsCheckcast (hasName isEnum isInterface isSynthetic erasureCoversOwner : Bool) : Bool :=
  hasName && !isEnum && !(isInterface && isSynthetic) && !erasureCoversOwner

theorem covered_owner_needs_no_checkcast (hasName isEnum isInterface isSynthetic : Bool) :
    needsCheckcast hasName isEnum isInterface isSynthetic true = false := by
  simp [needsCheckcast]

end ParserProofs.ErasedVirtualReceiver

end
