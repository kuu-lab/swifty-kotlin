import Std.Data.HashSet.Basic

section
namespace ParserProofs.LazyDelegateArguments

def lockSlot (modeFlags : List Bool) : Nat :=
  let candidates := modeFlags.dropLast.reverse
  match candidates.findIdx? (!·) with
  | some offset => candidates.length - offset
  | none => 0

theorem ignoresInitializer (arguments : List Bool) (first second : Bool) :
    lockSlot (arguments ++ [first]) = lockSlot (arguments ++ [second]) := by
  simp [lockSlot]

theorem noLockAmongModes (count : Nat) (initializer : Bool) :
    lockSlot (List.replicate count true ++ [initializer]) = 0 := by
  simp [lockSlot]

theorem selectsRightmostLock (earlier : List Bool) (trailingModes : Nat) (initializer : Bool) :
    lockSlot ((earlier ++ [false] ++ List.replicate trailingModes true) ++ [initializer]) =
      earlier.length + 1 := by
  have dropInitializer (arguments : List Bool) : (arguments ++ [initializer]).dropLast = arguments := by
    simp
  rw [lockSlot, dropInitializer]
  simp [List.findIdx?_cons]

end ParserProofs.LazyDelegateArguments

end

section

namespace ParserProofs.DelegateFactoryCandidateTiers

abbrev Tier := List UInt64

structure VisibleCandidates where
  localFactories : Tier
  receiver : Tier
  implicitReceivers : List Tier
  scope : Tier
  constructors : Tier

def orderedTiers (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier :=
  if hasExplicitReceiver then [candidates.scope]
  else
    [candidates.localFactories, candidates.receiver] ++ candidates.implicitReceivers ++
      [candidates.scope, candidates.constructors]

def select (candidates : VisibleCandidates) (hasExplicitReceiver : Bool) : List Tier := Id.run do
  let mut seen : Std.HashSet UInt64 := {}
  let mut selected : List Tier := []
  for tier in orderedTiers candidates hasExplicitReceiver do
    let mut distinct : Tier := []
    for symbol in tier do
      if !seen.contains symbol then
        seen := seen.insert symbol
        distinct := symbol :: distinct
    if !distinct.isEmpty then
      selected := distinct.reverse :: selected
  return selected.reverse

theorem explicitDependsOnScope (first second : VisibleCandidates) (sameScope : first.scope = second.scope) :
    select first true = select second true := by
  simp [select, orderedTiers, sameScope]

end ParserProofs.DelegateFactoryCandidateTiers

end

section
set_option warningAsError true

namespace ParserProofs.DelegateHandleStoragePlan

def ownerTopLevel : Nat := 0
def ownerClass : Nat := 1
def ownerInterface : Nat := 2
def ownerObject : Nat := 3
def ownerEnumClass : Nat := 4
def ownerOther : Nat := 5

def useGlobal : Nat := 0
def useDispatchField : Nat := 1
def useImplicitField : Nat := 2
def useEnumPropertyHelper : Nat := 3

def choose (ownerKind : Nat) (isObjectLiteralProperty hasFieldOffset hasDispatchReceiver hasImplicitReceiver hasEnumStorageName : Bool) : Nat :=
  if ownerKind == ownerEnumClass && hasImplicitReceiver && hasEnumStorageName then useEnumPropertyHelper
  else if hasFieldOffset &&
      (ownerKind == ownerClass || ownerKind == ownerInterface ||
        (ownerKind == ownerObject && isObjectLiteralProperty)) then
    if hasDispatchReceiver then useDispatchField
    else if hasImplicitReceiver then useImplicitField
    else useGlobal
  else useGlobal

theorem enumHelperPrecedesAnAvailableInstanceField :
    choose ownerEnumClass false true true true true = useEnumPropertyHelper := by decide

theorem classAndInterfaceFieldsPreferTheDispatchReceiver :
    choose ownerClass false true true true false = useDispatchField ∧
    choose ownerInterface false true true true false = useDispatchField ∧
    choose ownerClass false true false true false = useImplicitField := by decide

theorem objectLiteralUsesAFieldButSingletonObjectUsesGlobalStorage :
    choose ownerObject true true false true false = useImplicitField ∧
    choose ownerObject false true false true false = useGlobal := by decide

theorem topLevelAndOtherOwnersUseGlobalStorage :
    choose ownerTopLevel false true true true false = useGlobal ∧
    choose ownerOther false true true true true = useGlobal := by decide

theorem missingFieldOrReceiverUsesGlobalStorage :
    choose ownerClass false false true true false = useGlobal ∧
    choose ownerClass false true false false false = useGlobal := by decide

end ParserProofs.DelegateHandleStoragePlan

end

section
set_option warningAsError true

namespace ParserProofs.DelegateConstraintRefinement

structure Edge where
  subtype : Nat
  supertype : Nat

inductive Bound where
  | lower
  | upper
  deriving DecidableEq

def boundFor (subtypeSolved supertypeSolved : Bool) : Option Bound :=
  match subtypeSolved, supertypeSolved with
  | true, false => some .lower
  | false, true => some .upper
  | _, _ => none

def next (solved : Array Bool) (edges : Array Edge) (round : Nat) : Array (Nat × Bound) :=
  if round >= max 1 solved.size then #[] else Id.run do
    let mut actions := #[]
    let mut index := 0
    for edge in edges do
      if let some bound := boundFor (solved[edge.subtype]?.getD false)
          (solved[edge.supertype]?.getD false) then
        actions := actions.push (index, bound)
      index := index + 1
    return actions

theorem lower_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .lower ↔
      subtypeSolved = true ∧ supertypeSolved = false := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem upper_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .upper ↔
      subtypeSolved = false ∧ supertypeSolved = true := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem stops_at_round_limit (solved : Array Bool) (edges : Array Edge) (round : Nat)
    (exhausted : round ≥ max 1 solved.size) : next solved edges round = #[] := by
  simp [next, exhausted]

theorem preserves_edge_order_and_multiplicity :
    next #[true, false, true] #[⟨1, 2⟩, ⟨0, 1⟩, ⟨0, 2⟩, ⟨0, 1⟩] 0 =
      #[(0, .upper), (1, .lower), (3, .lower)] := by decide +kernel

theorem unbound_cycle_has_no_action :
    next #[false, false] #[⟨0, 1⟩, ⟨1, 0⟩] 0 = #[] := by decide +kernel

end ParserProofs.DelegateConstraintRefinement

end

section

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.PropertyAccessorSlots

structure AccessorInput where
  inheritedGetterSlot : Option Nat
  inheritedSetterSlot : Option Nat
  mutable : Bool
  deriving BEq, DecidableEq, Repr

structure AccessorAssignment where
  getterSlot : Nat
  setterSlot : Option Nat
  deriving BEq, DecidableEq, Repr

structure AssignmentStep where
  assignment : AccessorAssignment
  nextSlot : Nat
  deriving BEq, DecidableEq, Repr

structure AllocationPlan where
  assignments : List AccessorAssignment
  nextSlot : Nat
  deriving BEq, DecidableEq, Repr

def assignOne (input : AccessorInput) (next : Nat) : AssignmentStep :=
  let getterResult :=
    match input.inheritedGetterSlot with
    | some slot => (slot, next)
    | none => (next, next + 1)
  let getterSlot := getterResult.1
  let nextAfterGetter := getterResult.2
  if input.mutable then
    match input.inheritedSetterSlot with
    | some slot =>
        { assignment := { getterSlot := getterSlot, setterSlot := some slot }, nextSlot := nextAfterGetter }
    | none =>
        { assignment := { getterSlot := getterSlot, setterSlot := some nextAfterGetter }, nextSlot := nextAfterGetter + 1 }
  else
    { assignment := { getterSlot := getterSlot, setterSlot := none }, nextSlot := nextAfterGetter }

def planFrom : List AccessorInput → Nat → AllocationPlan
  | [], next => { assignments := [], nextSlot := next }
  | input :: rest, next =>
      let step := assignOne input next
      let tail := planFrom rest step.nextSlot
      { assignments := step.assignment :: tail.assignments, nextSlot := tail.nextSlot }

def freshCount (input : AccessorInput) : Nat :=
  (if input.inheritedGetterSlot.isSome then 0 else 1) +
    (if input.mutable && !input.inheritedSetterSlot.isSome then 1 else 0)

def totalFreshCount : List AccessorInput → Nat
  | [] => 0
  | input :: rest => freshCount input + totalFreshCount rest

def plan (inputs : List AccessorInput) (next : Nat) : AllocationPlan :=
  planFrom inputs next

theorem inherited_getter_slot_is_preserved (getter setter : Option Nat) (mutable : Bool) (next slot : Nat)
    (h : getter = some slot) :
    (assignOne { inheritedGetterSlot := getter, inheritedSetterSlot := setter, mutable := mutable } next).assignment.getterSlot = slot := by
  cases mutable <;> cases setter <;> simp [assignOne, h]

theorem inherited_setter_slot_is_preserved (input : AccessorInput) (next slot : Nat)
    (hmutable : input.mutable = true) (h : input.inheritedSetterSlot = some slot) :
    (assignOne input next).assignment.setterSlot = some slot := by
  simp [assignOne, hmutable, h]

theorem fresh_getter_uses_next_slot (getter setter : Option Nat) (mutable : Bool) (next : Nat)
    (h : getter = none) :
    (assignOne { inheritedGetterSlot := getter, inheritedSetterSlot := setter, mutable := mutable } next).assignment.getterSlot = next := by
  cases mutable <;> cases setter <;> simp [assignOne, h]

theorem fresh_mutable_setter_follows_fresh_getter (input : AccessorInput) (next : Nat)
    (hmutable : input.mutable = true) (hgetter : input.inheritedGetterSlot = none)
    (hsetter : input.inheritedSetterSlot = none) :
    (assignOne input next).assignment.setterSlot = some ((assignOne input next).assignment.getterSlot + 1) := by
  simp [assignOne, hmutable, hgetter, hsetter]

theorem fresh_mutable_accessor_slots_differ (input : AccessorInput) (next : Nat)
    (hmutable : input.mutable = true) (hgetter : input.inheritedGetterSlot = none)
    (hsetter : input.inheritedSetterSlot = none) :
    (assignOne input next).assignment.setterSlot ≠ some (assignOne input next).assignment.getterSlot := by
  simp [assignOne, hmutable, hgetter, hsetter]

theorem assign_one_next_eq_add_fresh_count (input : AccessorInput) (next : Nat) :
    (assignOne input next).nextSlot = next + freshCount input := by
  cases input with
  | mk getter setter mutable =>
      cases getter <;> cases setter <;> cases mutable <;> simp [assignOne, freshCount, Nat.add_assoc]

theorem plan_next_eq_start_plus_fresh_count : (inputs : List AccessorInput) → (next : Nat) →
    (planFrom inputs next).nextSlot = next + totalFreshCount inputs
  | [], next => rfl
  | input :: rest, next => by
      rw [planFrom, plan_next_eq_start_plus_fresh_count rest (assignOne input next).nextSlot,
        assign_one_next_eq_add_fresh_count]
      simp [totalFreshCount, Nat.add_assoc]

namespace Interface

inductive Owner where
  | other | collection | map | closedFloatingPointRange | continuation | sendChannel
  deriving BEq

inductive Name where
  | other | size | entries | keys | values | start | endInclusive | context | isClosedForSend
  deriving BEq

structure Candidate where
  index : Nat
  name : Name
  nameOrder : Nat
  symbolOrder : Nat
  isPrivate : Bool
  isDeclared : Bool
  runtimeLinked : Bool
  mutable : Bool

def usesCollectionSlot (owner : Owner) (name : Name) : Bool :=
  match owner, name with
  | .collection, .size | .map, .size | .map, .entries | .map, .keys | .map, .values => true
  | _, _ => false

def acceptsBridge (owner : Owner) (name : Name) : Bool :=
  usesCollectionSlot owner name ||
    (owner == .continuation && name == .context) ||
    (owner == .sendChannel && name == .isClosedForSend)

def eligible (owner : Owner) (candidate : Candidate) : Bool :=
  !candidate.isPrivate &&
    (!candidate.runtimeLinked || acceptsBridge owner candidate.name) &&
    (candidate.isDeclared || usesCollectionSlot owner candidate.name ||
      (owner == .closedFloatingPointRange &&
        (candidate.name == .start || candidate.name == .endInclusive)))

def orderedCandidates (owner : Owner) (sizeOrder : Nat) (candidates : List Candidate) :
    List Candidate :=
  let getters := candidates.filter (eligible owner)
  let getters :=
    if usesCollectionSlot owner .size && !(getters.any (fun row => row.name == .size)) then
      { index := candidates.length, name := .size, nameOrder := sizeOrder, symbolOrder := 0,
        isPrivate := false, isDeclared := false, runtimeLinked := false, mutable := false } :: getters
    else getters
  getters.mergeSort fun a b =>
    a.nameOrder < b.nameOrder || (a.nameOrder == b.nameOrder && a.symbolOrder ≤ b.symbolOrder)

def planSlots (base : Nat) (getters : List Candidate) : List (Nat × AccessorAssignment) :=
  let getterPlan := plan (getters.map fun _ => ⟨none, none, false⟩) base
  let setterInputs := getters.zipWith (fun candidate getter =>
    ⟨some getter.getterSlot, none, candidate.mutable⟩) getterPlan.assignments
  getters.zipWith (fun candidate assignment => (candidate.index, assignment))
    (plan setterInputs getterPlan.nextSlot).assignments

def planInterface (owner : Owner) (base sizeOrder : Nat) (candidates : List Candidate) :
    List (Nat × AccessorAssignment) :=
  planSlots base (orderedCandidates owner sizeOrder candidates)

theorem private_never_eligible (owner : Owner) (candidate : Candidate)
    (h : candidate.isPrivate = true) : eligible owner candidate = false := by
  simp [eligible, h]

theorem bridge_without_fallback_never_eligible (owner : Owner) (candidate : Candidate)
    (linked : candidate.runtimeLinked = true) (noFallback : acceptsBridge owner candidate.name = false) :
    eligible owner candidate = false := by
  simp [eligible, linked, noFallback]

end Interface

end ParserProofs.PropertyAccessorSlots
end

section
namespace ParserProofs.PropertyFieldTarget

structure Facts where
  isExtension : Bool
  isDelegated : Bool
  hasAbstractModifier : Bool
  hasAbstractSymbol : Bool
  isInterfaceMember : Bool
  hasExplicitBackingField : Bool
  isMutable : Bool
  getterHasBody : Bool
  setterHasBody : Bool

inductive Plan where
  | reject
  | allow
  | inspectAccessors
  deriving DecidableEq

def excludesField (facts : Facts) : Bool :=
  facts.isExtension || facts.isDelegated || facts.hasAbstractModifier ||
    facts.hasAbstractSymbol || facts.isInterfaceMember

def hasKnownField (facts : Facts) : Bool :=
  facts.hasExplicitBackingField || !facts.getterHasBody ||
    (facts.isMutable && !facts.setterHasBody)

def plan (facts : Facts) : Plan :=
  if excludesField facts then .reject
  else if hasKnownField facts then .allow
  else .inspectAccessors

theorem rejectBeforeStorage (facts : Facts) (excluded : excludesField facts = true) :
    plan facts = .reject := by
  simp [plan, excluded]

theorem allowWithoutInspection (facts : Facts) (included : excludesField facts = false)
    (known : hasKnownField facts = true) : plan facts = .allow := by
  simp [plan, included, known]

theorem inspectOnlyUndecided (facts : Facts) :
    plan facts = .inspectAccessors ↔ excludesField facts = false ∧ hasKnownField facts = false := by
  cases excluded : excludesField facts <;> cases known : hasKnownField facts <;>
    simp [plan, excluded, known]

theorem preservesEligibility (facts : Facts) (getterUsesField setterUsesField : Bool) :
    (match plan facts with
    | .reject => false
    | .allow => true
    | .inspectAccessors => getterUsesField || setterUsesField) =
      (!excludesField facts && (hasKnownField facts || getterUsesField || setterUsesField)) := by
  cases excluded : excludesField facts <;> cases known : hasKnownField facts <;>
    simp [plan, excluded, known]

end ParserProofs.PropertyFieldTarget
end

section
namespace ParserProofs.PropertyInitialization

inductive Owner where
  | file
  | function
  | nominal
  | interface
  | annotationClass
  deriving BEq, Repr, DecidableEq

inductive Accessor where
  | absent
  | bodiless
  | withBody
  deriving BEq, Repr, DecidableEq

inductive Diagnostic where
  | none
  | extensionNeedsAccessors
  | mustInitialize
  | interfaceBackingField
  | mustInitializeOrBeAbstract
  | ordinaryExtensionInitializer
  deriving Repr, DecidableEq

inductive Plan where
  | done (diagnostic : Diagnostic)
  | scan (withoutBackingField withBackingField : Diagnostic)
  deriving Repr, DecidableEq

structure Facts where
  isAbstract : Bool := false
  isLateinit : Bool := false
  isExpect : Bool := false
  isExternal : Bool := false
  hasInitializer : Bool := false
  hasDelegate : Bool := false
  hasExplicitBackingField : Bool := false
  owner : Owner := .file
  ownerIsExpect : Bool := false
  allowsImperativeInit : Bool := false
  defersInitialization : Bool := false
  isExtension : Bool := false
  isCompanion : Bool := false
  isVar : Bool := false
  getter : Accessor := .absent
  setter : Accessor := .absent
  deriving Repr

def ownerExempts (facts : Facts) : Bool :=
  match facts.owner with
  | .file | .function => false
  | .annotationClass => facts.ownerIsExpect
  | .nominal | .interface =>
    facts.ownerIsExpect ||
      (facts.owner == .interface && facts.getter == .absent && facts.setter == .absent) ||
      facts.allowsImperativeInit || facts.defersInitialization

def missingInitialization (facts : Facts) : Diagnostic :=
  match facts.owner with
  | .interface => .interfaceBackingField
  | .file => .mustInitialize
  | _ =>
    if facts.getter == .withBody || facts.setter == .withBody then .mustInitialize
    else .mustInitializeOrBeAbstract

-- Stored companion extensions are explicitly supported. Other special
-- initializer diagnostics (e.g. interface or custom accessor) are separate.
def hasOrdinaryExtensionInitializer (facts : Facts) : Bool :=
  facts.isExtension && facts.hasInitializer && !facts.isCompanion &&
    !facts.hasDelegate && !facts.hasExplicitBackingField &&
    facts.getter == .absent && facts.setter == .absent &&
    (facts.owner == .file || facts.owner == .nominal)

def plan (facts : Facts) : Plan :=
  if hasOrdinaryExtensionInitializer facts then
    .done .ordinaryExtensionInitializer
  else if facts.isAbstract || facts.isLateinit || facts.isExpect || facts.isExternal ||
     facts.hasInitializer || facts.hasDelegate || facts.hasExplicitBackingField ||
     ownerExempts facts then
    .done .none
  else if facts.isExtension && (facts.getter == .absent || (facts.isVar && facts.setter == .absent)) then
    .done .extensionNeedsAccessors
  else
    let missing := missingInitialization facts
    let hasRequiredBodies := facts.getter == .withBody && (!facts.isVar || facts.setter == .withBody)
    .scan (if hasRequiredBodies then .none else missing) missing

theorem initializedSkipsScan (facts : Facts) (h : facts.hasInitializer = true)
    (ordinary : hasOrdinaryExtensionInitializer facts = false) :
    plan facts = .done .none := by
  simp [plan, ordinary, h]

theorem ordinaryExtensionInitializerRejected (facts : Facts)
    (ordinary : hasOrdinaryExtensionInitializer facts = true) :
    plan facts = .done .ordinaryExtensionInitializer := by
  simp [plan, ordinary]

theorem companionExtensionInitializerSkipsScan :
    plan { isExtension := true, isCompanion := true, hasInitializer := true } =
      .done .none := rfl

theorem extensionWithMissingAccessorSkipsScan :
    plan { owner := .nominal, isExtension := true, isVar := true, getter := .withBody } =
      .done .extensionNeedsAccessors := rfl

theorem customInterfaceAccessorsRequireNoBackingField :
    plan { owner := .interface, isVar := true, getter := .withBody, setter := .withBody } =
      .scan .none .interfaceBackingField := rfl

theorem annotationDeferralStillRequiresInitialization :
    plan { owner := .annotationClass, allowsImperativeInit := true, defersInitialization := true } =
      .scan .mustInitializeOrBeAbstract .mustInitializeOrBeAbstract := rfl

end ParserProofs.PropertyInitialization
end

section
namespace ParserProofs.PropertyReferenceInterfaceRegistration

structure Input where
  methodKind : UInt8
  setterAvailable : Bool
  implementationReturnsString : Bool
  interfaceSignatureAvailable : Bool
  deriving BEq, DecidableEq, Repr

inductive Route where
  | omitted
  | getterItableBridge
  | getterErasedStringBridge
  | setterItableBridge
  | getDelegateItableBridge
  deriving BEq, DecidableEq, Repr

def select (input : Input) : Route :=
  if input.methodKind == 1 || input.methodKind == 2 then
    if input.implementationReturnsString && input.interfaceSignatureAvailable then
      .getterErasedStringBridge
    else
      .getterItableBridge
  else if input.methodKind == 3 && input.setterAvailable then
    .setterItableBridge
  else if input.methodKind == 4 then
    .getDelegateItableBridge
  else
    .omitted

def routeTag : Route → UInt8
  | .omitted => 0
  | .getterItableBridge => 1
  | .getterErasedStringBridge => 2
  | .setterItableBridge => 3
  | .getDelegateItableBridge => 4

theorem get_string_return_uses_erased_bridge (input : Input)
    (hmethod : input.methodKind = 1)
    (hstring : input.implementationReturnsString = true)
    (hsignature : input.interfaceSignatureAvailable = true) :
    select input = .getterErasedStringBridge := by
  simp [select, hmethod, hstring, hsignature]

theorem invoke_string_return_uses_erased_bridge (input : Input)
    (hmethod : input.methodKind = 2)
    (hstring : input.implementationReturnsString = true)
    (hsignature : input.interfaceSignatureAvailable = true) :
    select input = .getterErasedStringBridge := by
  simp [select, hmethod, hstring, hsignature]

theorem set_requires_setter_implementation (input : Input)
    (hmethod : input.methodKind = 3)
    (hsetter : input.setterAvailable = false) :
    select input = .omitted := by
  simp [select, hmethod, hsetter]

theorem set_uses_standard_itable_bridge (input : Input)
    (hmethod : input.methodKind = 3)
    (hsetter : input.setterAvailable = true) :
    select input = .setterItableBridge := by
  simp [select, hmethod, hsetter]

theorem get_delegate_uses_standard_itable_bridge (input : Input)
    (hmethod : input.methodKind = 4) :
    select input = .getDelegateItableBridge := by
  simp [select, hmethod]

theorem unsupported_method_is_omitted (input : Input)
    (hget : input.methodKind ≠ 1)
    (hinvoke : input.methodKind ≠ 2)
    (hset : input.methodKind ≠ 3)
    (hgetDelegate : input.methodKind ≠ 4) :
    select input = .omitted := by
  simp [select, hget, hinvoke, hset, hgetDelegate]

end ParserProofs.PropertyReferenceInterfaceRegistration
end

section
namespace ParserProofs.PropertyStubCreatePlan

inductive StubKind where
  | localStub
  | realWrapper
  | cachedTypedStub
deriving DecidableEq, Repr

inductive Shape where
  | property0
  | mutableProperty0
  | property1
  | mutableProperty1
  | property2
  | mutableProperty2
deriving DecidableEq, Repr

def Shape.arity : Shape → Nat
  | .property0 | .mutableProperty0 => 0
  | .property1 | .mutableProperty1 => 1
  | .property2 | .mutableProperty2 => 2

def Shape.isMutable : Shape → Bool
  | .mutableProperty0 | .mutableProperty1 | .mutableProperty2 => true
  | .property0 | .property1 | .property2 => false

structure Input where
  isLocal : Bool
  ownerKind : UInt8
  hasExtensionReceiver : Bool
  isMutable : Bool
  wrapperAvailable : Bool
  hasDelegateValue : Bool
deriving Repr

structure Decision where
  kind : StubKind
  shape : Shape
  hasOwnerReceiver : Bool
  hasExtensionReceiver : Bool
  attachDescription : Bool
  attachDelegateHandle : Bool
deriving DecidableEq, Repr

def isNominalOwnerKind (ownerKind : UInt8) : Bool :=
  ownerKind == 1 || ownerKind == 2 || ownerKind == 3 || ownerKind == 4 || ownerKind == 5

def selectShape (isLocal hasOwnerReceiver hasExtensionReceiver isMutable : Bool) : Shape :=
  if isLocal then
    if isMutable then .mutableProperty0 else .property0
  else if hasOwnerReceiver && hasExtensionReceiver then
    if isMutable then .mutableProperty2 else .property2
  else if hasOwnerReceiver || hasExtensionReceiver then
    if isMutable then .mutableProperty1 else .property1
  else if isMutable then .mutableProperty0 else .property0

def decide (input : Input) : Decision :=
  let hasOwnerReceiver := isNominalOwnerKind input.ownerKind
  let shape := selectShape input.isLocal hasOwnerReceiver input.hasExtensionReceiver input.isMutable
  let kind :=
    if input.isLocal then .localStub
    else if input.wrapperAvailable then .realWrapper
    else .cachedTypedStub
  {
    kind := kind
    shape := shape
    hasOwnerReceiver := hasOwnerReceiver
    hasExtensionReceiver := input.hasExtensionReceiver
    attachDescription := !input.isLocal
    attachDelegateHandle := !input.isLocal && !input.wrapperAvailable && input.hasDelegateValue
  }

def StubKind.code : StubKind → Nat
  | .localStub => 0
  | .realWrapper => 1
  | .cachedTypedStub => 2

def Shape.code : Shape → Nat
  | .property0 => 0
  | .mutableProperty0 => 1
  | .property1 => 2
  | .mutableProperty1 => 3
  | .property2 => 4
  | .mutableProperty2 => 5

def boolCode (value : Bool) : Nat := if value then 1 else 0

def encode (decision : Decision) : UInt16 :=
  UInt16.ofNat (
    StubKind.code decision.kind +
    4 * Shape.code decision.shape +
    32 * boolCode decision.hasOwnerReceiver +
    64 * boolCode decision.hasExtensionReceiver +
    128 * boolCode decision.attachDescription +
    256 * boolCode decision.attachDelegateHandle
  )

theorem local_precedes_wrapper (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := true
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := true
      hasDelegateValue := hasDelegateValue
    }).kind = .localStub := by
  simp [decide]

theorem wrapper_precedes_cached (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := true
      hasDelegateValue := hasDelegateValue
    }).kind = .realWrapper := by
  simp [decide]

theorem missing_wrapper_uses_cached_stub (ownerKind : UInt8) (hasExtensionReceiver isMutable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := ownerKind
      hasExtensionReceiver := hasExtensionReceiver
      isMutable := isMutable
      wrapperAvailable := false
      hasDelegateValue := hasDelegateValue
    }).kind = .cachedTypedStub := by
  simp [decide]

theorem member_extension_has_two_receivers (isMutable wrapperAvailable hasDelegateValue : Bool) :
    (decide {
      isLocal := false
      ownerKind := 1
      hasExtensionReceiver := true
      isMutable := isMutable
      wrapperAvailable := wrapperAvailable
      hasDelegateValue := hasDelegateValue
    }).shape.arity = 2 := by
  cases isMutable <;> simp [decide, selectShape, isNominalOwnerKind, Shape.arity]

theorem description_is_nonlocal (input : Input) :
    (decide input).attachDescription = !input.isLocal := by
  simp [decide]

theorem delegate_handle_requires_cached_value (input : Input) :
    (decide input).attachDelegateHandle =
      (!input.isLocal && !input.wrapperAvailable && input.hasDelegateValue) := by
  simp [decide]

end ParserProofs.PropertyStubCreatePlan
end

end
