import Init.Data.List.Sort
import ParserProofs.SemaObjectsVisibility
import Std.Data.HashSet.Lemmas

set_option warningAsError true


-- Original module: ParserProofs.InheritedPropertyVisibility


namespace ParserProofs.InheritedPropertyVisibility

open DeclarationVisibility

structure Property where
  name : UInt32
  visibility : Visibility

inductive Member where
  | missing
  | other
  | property (info : Property)

structure SourceProperty where
  name : UInt32
  modifiers : Modifiers
  isOverride : Bool

structure Graph (m : Type → Type) where
  parents : UInt32 → m (List UInt32)
  children : UInt32 → m (List UInt32)
  member : UInt32 → m Member
  owner : UInt32 → m (Option UInt32)
  sourceProperty : UInt32 → m (Option SourceProperty)

def Property.matches (property : Property) (name : UInt32) : Bool :=
  property.name == name && decide (property.visibility ≠ .privateScope)

theorem matches_iff (property : Property) (name : UInt32) :
    property.matches name = true ↔
      property.name = name ∧ property.visibility ≠ .privateScope := by
  simp [Property.matches]

def SourceProperty.inheritsVisibility (property : SourceProperty) : Bool :=
  let modifiers := property.modifiers
  property.isOverride &&
    !(modifiers.hasPublic || modifiers.hasInternal || modifiers.hasProtected || modifiers.hasPrivate)

@[specialize] private def firstInGraph [Monad m] (start : List UInt32)
    (excluding : UInt32) (step : UInt32 → m (Sum (List UInt32) α)) : m (Option α) := do
  let mut visited := ({} : Std.HashSet UInt32).insert excluding
  let mut pending := start
  repeat
    let current :: siblings := pending | break
    pending := siblings
    unless visited.contains current do
      visited := visited.insert current
      match ← step current with
      | .inl next => pending := next ++ siblings
      | .inr result => return some result
  return none

@[specialize] def nearestOverriddenProperty [Monad m] (graph : Graph m) (owner name : UInt32) :
    m (Option UInt32) := do
  firstInGraph (← graph.parents owner) owner fun current => do
    if let .missing := ← graph.member current then
      return .inl []
    for child in ← graph.children current do
      if let .property property := ← graph.member child then
        if property.matches name then return .inr child
    return .inl (← graph.parents current)

@[specialize] private def baseProperty [Monad m] (graph : Graph m) (id name : UInt32) :
    m (List UInt32) := do
  let some owner ← graph.owner id | return []
  return (← nearestOverriddenProperty graph owner name).toList

@[specialize] def inheritedVisibility [Monad m] (graph : Graph m) (property : UInt32) :
    m (Option Visibility) := do
  let .property root ← graph.member property | return none
  firstInGraph (← baseProperty graph property root.name) property fun current => do
    let .property member ← graph.member current | return .inl []
    let some source ← graph.sourceProperty current | return .inr member.visibility
    if source.inheritsVisibility then
      return .inl (← baseProperty graph current source.name)
    return .inr (declaredVisibility source.modifiers)

end ParserProofs.InheritedPropertyVisibility

-- Original module: ParserProofs.IndexedAccessControl

set_option warningAsError true

namespace ParserProofs.IndexedAccessControl

inductive Stage where
  | start | afterExpression | afterComma | finish | done
  deriving DecidableEq

inductive Action where
  | invalid | parseExpression | consumeComma | finish | accept | reject
  deriving DecidableEq

structure Facts where
  atClose : Bool
  atComma : Bool
  parseSucceeded : Bool
  hasIndices : Bool

def step (stage : Stage) (facts : Facts) : Action × Stage :=
  match stage with
  | .start =>
    if facts.atClose then (.finish, .finish) else (.parseExpression, .afterExpression)
  | .afterExpression =>
    if !facts.parseSucceeded then (.finish, .finish)
    else if facts.atComma then (.consumeComma, .afterComma)
    else (.finish, .finish)
  | .afterComma => (.parseExpression, .afterExpression)
  | .finish =>
    if facts.hasIndices then (.accept, .done) else (.reject, .done)
  | .done => (.invalid, .done)

theorem startConsumesCloseBeforeRejectingEmptyAccess (facts : Facts) (closed : facts.atClose = true) :
    step .start facts = (.finish, .finish) := by
  simp [step, closed]

theorem startParsesNonEmptyAccess (facts : Facts) (notClosed : facts.atClose = false) :
    step .start facts = (.parseExpression, .afterExpression) := by
  simp [step, notClosed]

theorem commaContinuesAfterSuccessfulExpression (facts : Facts)
    (parsed : facts.parseSucceeded = true) (comma : facts.atComma = true) :
    step .afterExpression facts = (.consumeComma, .afterComma) := by
  simp [step, parsed, comma]

theorem missingExpressionFinishesAtCurrentPosition (facts : Facts)
    (failed : facts.parseSucceeded = false) :
    step .afterExpression facts = (.finish, .finish) := by
  simp [step, failed]

theorem closeWithoutCommaFinishes (facts : Facts)
    (parsed : facts.parseSucceeded = true) (noComma : facts.atComma = false) :
    step .afterExpression facts = (.finish, .finish) := by
  simp [step, parsed, noComma]

theorem afterCommaAlwaysAttemptsAnotherExpression (facts : Facts) :
    step .afterComma facts = (.parseExpression, .afterExpression) := rfl

theorem finalAcceptanceRequiresAnIndex (facts : Facts) :
    step .finish facts = (if facts.hasIndices then (.accept, .done) else (.reject, .done)) := by
  cases h : facts.hasIndices <;> simp [step, h]

end ParserProofs.IndexedAccessControl

-- Original module: ParserProofs.PropertyDelegateThisRef

set_option warningAsError true

namespace ParserProofs.PropertyDelegateThisRef

/-- The lexical owner kinds that can supply a dispatch receiver. `other`
    covers a present owner that is not a nominal dispatch owner, while `none`
    covers top-level and ownerless declarations. -/
inductive OwnerKind where
  | none
  | class_
  | interface
  | object
  | enumClass
  | other
  deriving DecidableEq

inductive Operation where
  | accessor
  | provideDelegate
  deriving DecidableEq

/-- The receiver source selected for the delegate convention call. The two
    owner fallback routes stay distinct because accessors use an empty argument
    list while `provideDelegate` uses the owner's type parameters. -/
inductive Route where
  | nullableAny
  | extensionReceiver
  | implicitReceiver
  | ownerTypeEmptyArgs
  | ownerTypeTypeParameterArgs
  | dispatchReceiver
  deriving DecidableEq

structure Plan where
  route : Route
  receiverIndex : Option Nat
  deriving DecidableEq

def fixed (route : Route) : Plan := ⟨route, none⟩

def isDispatchOwner : OwnerKind → Bool
  | .class_ | .interface | .object | .enumClass => true
  | .none | .other => false

/-- The index of the first receiver whose type is a nominal subtype of the
    property owner. Subtype checks themselves are host type-system oracle
    inputs; this function only preserves their lookup order. -/
def firstSubtypeIndex (receiverSubtypes : List Bool) : Option Nat :=
  ((receiverSubtypes.zipIdx).find? fun entry => entry.1).map Prod.snd

def selectAccessorPlan (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) : Plan :=
  if propertyIsLocal then fixed .nullableAny
  else if hasExtensionReceiver then fixed .extensionReceiver
  else if isDispatchOwner owner then
    if hasImplicitReceiver then fixed .implicitReceiver else fixed .ownerTypeEmptyArgs
  else fixed .nullableAny

def selectProvideDelegatePlan (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) (receiverSubtypes : List Bool) : Plan :=
  if propertyIsLocal then fixed .nullableAny
  else if isDispatchOwner owner then
    match firstSubtypeIndex receiverSubtypes with
    | some index => ⟨.dispatchReceiver, some index⟩
    | none => fixed .ownerTypeTypeParameterArgs
  else selectAccessorPlan false hasExtensionReceiver hasImplicitReceiver owner

def selectPlan (operation : Operation) (propertyIsLocal hasExtensionReceiver hasImplicitReceiver : Bool)
    (owner : OwnerKind) (receiverSubtypes : List Bool) : Plan :=
  match operation with
  | .accessor => selectAccessorPlan propertyIsLocal hasExtensionReceiver hasImplicitReceiver owner
  | .provideDelegate =>
      selectProvideDelegatePlan propertyIsLocal hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes

/-- The ordered-receiver search is exactly the first matching entry in the
    zipped input order: the match is true and every preceding entry is false. -/
theorem first_subtype_search_order (receiverSubtypes : List Bool) (entry : Bool × Nat) :
    (receiverSubtypes.zipIdx.find? fun item => item.1) = some entry ↔
      entry.1 = true ∧
        ∃ before after, receiverSubtypes.zipIdx = before ++ entry :: after ∧
          ∀ prior ∈ before, (!prior.1) = true := by
  simpa using
    (List.find?_eq_some_iff_append (xs := receiverSubtypes.zipIdx)
      (p := fun item : Bool × Nat => item.1) (b := entry))

theorem first_subtype_index_is_ordered_match (receiverSubtypes : List Bool) (index : Nat) :
    firstSubtypeIndex receiverSubtypes = some index →
      ∃ entry, entry.2 = index ∧ entry.1 = true ∧
        ∃ before after, receiverSubtypes.zipIdx = before ++ entry :: after ∧
          ∀ prior ∈ before, (!prior.1) = true := by
  intro found
  unfold firstSubtypeIndex at found
  rw [Option.map_eq_some_iff] at found
  obtain ⟨entry, matched, indexEq⟩ := found
  refine ⟨entry, indexEq, ?_⟩
  exact (first_subtype_search_order receiverSubtypes entry).mp matched

theorem local_wins_for_every_operation (operation : Operation)
    (hasExtensionReceiver hasImplicitReceiver : Bool) (owner : OwnerKind) (receiverSubtypes : List Bool) :
    selectPlan operation true hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes = fixed .nullableAny := by
  cases operation <;> rfl

theorem accessor_extension_beats_owner (hasImplicitReceiver : Bool) (owner : OwnerKind) :
    selectAccessorPlan false true hasImplicitReceiver owner = fixed .extensionReceiver := rfl

theorem accessor_dispatch_owner_uses_implicit_receiver (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectAccessorPlan false false true owner = fixed .implicitReceiver := by
  simp [selectAccessorPlan, dispatch]

theorem accessor_dispatch_owner_falls_back_to_empty_owner_type (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectAccessorPlan false false false owner = fixed .ownerTypeEmptyArgs := by
  simp [selectAccessorPlan, dispatch]

theorem provide_delegate_uses_first_ordered_subtype (owner : OwnerKind) (receiverSubtypes : List Bool)
    (index : Nat) (dispatch : isDispatchOwner owner = true)
    (found : firstSubtypeIndex receiverSubtypes = some index) :
    selectProvideDelegatePlan false false false owner receiverSubtypes = ⟨.dispatchReceiver, some index⟩ := by
  simp [selectProvideDelegatePlan, dispatch, found]

theorem provide_delegate_falls_back_to_generic_owner_type (owner : OwnerKind)
    (dispatch : isDispatchOwner owner = true) :
    selectProvideDelegatePlan false false false owner [] = fixed .ownerTypeTypeParameterArgs := by
  simp [selectProvideDelegatePlan, dispatch, firstSubtypeIndex]

theorem provide_delegate_non_owner_uses_accessor_shape
    (hasExtensionReceiver hasImplicitReceiver : Bool) (owner : OwnerKind) (receiverSubtypes : List Bool)
    (notDispatch : isDispatchOwner owner = false) :
    selectProvideDelegatePlan false hasExtensionReceiver hasImplicitReceiver owner receiverSubtypes =
      selectAccessorPlan false hasExtensionReceiver hasImplicitReceiver owner := by
  simp [selectProvideDelegatePlan, notDispatch]

theorem top_level_without_extension_is_nullable_any (operation : Operation) (hasImplicitReceiver : Bool) :
    selectPlan operation false false hasImplicitReceiver .none [] = fixed .nullableAny := by
  cases operation <;> rfl

theorem extension_receiver_differs_from_top_level (operation : Operation) (hasImplicitReceiver : Bool) :
    selectPlan operation false true hasImplicitReceiver .none [] = fixed .extensionReceiver := by
  cases operation <;> rfl

end ParserProofs.PropertyDelegateThisRef

-- Original module: ParserProofs.LateinitIsInitialized

namespace ParserProofs.LateinitIsInitialized

inductive Query where
  | valueIsKProperty0
  | isUnbound
  | propertyFlags
  | owner
  | declaringFile
  | parent
  deriving DecidableEq

inductive Decision where
  | deferToMemberLookup
  | accept
  | requiresPropertyLiteral
  | requiresLateinitProperty
  | inaccessibleBackingField
  deriving DecidableEq

def absent : UInt64 := 0xffffffffffffffff
def packageOwner : UInt64 := 0xfffffffffffffffe

def enclosingContains [Monad m] (parent : UInt64 → m UInt64) (owner : UInt64) :
    Nat → UInt64 → m Bool
  | 0, _ => pure false
  | fuel + 1, scope => do
    if scope == absent then return false
    if scope == owner then return true
    enclosingContains parent owner fuel (← parent scope)

def decide [Monad m] (literal : Bool) (currentFile enclosingClass : UInt64)
    (symbolCount : Nat) (query : Query → UInt64 → m UInt64) : m Decision := do
  if !literal then
    return if (← query .valueIsKProperty0 0) != 0 then .requiresPropertyLiteral
      else .deferToMemberLookup
  if (← query .isUnbound 0) != 0 then return .deferToMemberLookup
  if (← query .propertyFlags 0) != 3 then return .requiresLateinitProperty
  let owner ← query .owner 0
  if owner == absent then return .accept
  let accessible ← if owner == packageOwner then
    pure ((← query .declaringFile 0) == currentFile)
  else
    enclosingContains (query .parent) owner symbolCount enclosingClass
  return if accessible then .accept else .inaccessibleBackingField

theorem nonLiteralUsesOnlyValueType (file scope : UInt64) (count : Nat)
    (query : Query → UInt64 → UInt64) :
    decide (m := Id) false file scope count query =
      (if query .valueIsKProperty0 0 != 0 then Decision.requiresPropertyLiteral
        else Decision.deferToMemberLookup) := by
  rfl

theorem unboundDefers (file scope : UInt64) (count : Nat)
    (query : Query → UInt64 → UInt64) (unbound : query .isUnbound 0 ≠ 0) :
    decide (m := Id) true file scope count query = .deferToMemberLookup := by
  simp [decide, unbound, pure, bind]

theorem enclosingContainsOwner (parent : UInt64 → Id UInt64) (owner : UInt64)
    (fuel : Nat) (known : owner ≠ absent) :
    enclosingContains parent owner (fuel + 1) owner = true := by
  simp [enclosingContains, known, pure]

end ParserProofs.LateinitIsInitialized

-- Original module: ParserProofs.SyntheticCompanionInitialization


set_option warningAsError true

namespace ParserProofs.SyntheticCompanionInitialization

inductive OwnerKind where
  | ineligible
  | classNominal
  | interface
  | enumClass
  deriving BEq, DecidableEq, Repr, Inhabited

structure Candidate where
  symbol : Nat
  isObject : Bool
  isSynthetic : Bool
  isExpect : Bool
  isExternal : Bool
  ownerKind : OwnerKind
  ownerCompanionMatches : Bool
  orderingKey : List Nat
  deriving BEq, DecidableEq, Repr, Inhabited

structure PlanEntry where
  symbol : Nat
  emitNominal : Bool
  deriving BEq, DecidableEq, Repr, Inhabited

/-- The semantic gate copied from KIR lowering: only an internally synthesized,
    non-expect companion object owned by a class, interface or enum class is
    materialized, and the owner must still regard this object as its companion. -/
def eligible (candidate : Candidate) : Bool :=
  candidate.isObject &&
    candidate.isSynthetic &&
    !candidate.isExpect &&
    !candidate.isExternal &&
    candidate.ownerCompanionMatches &&
    (candidate.ownerKind == .classNominal ||
      candidate.ownerKind == .interface ||
      candidate.ownerKind == .enumClass)

/-- UTF-8/Unicode-scalar lexicographic order transported as one scalar per word. -/
def scalarLexLess : List Nat → List Nat → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | leftHead :: leftTail, rightHead :: rightTail =>
    if leftHead < rightHead then
      true
    else if leftHead == rightHead then
      scalarLexLess leftTail rightTail
    else
      false

/-- Names are the primary ordering key. Symbol IDs only order the otherwise
    impossible same-name tie so malformed input still has one deterministic plan. -/
def precedes (left right : Candidate) : Bool :=
  if left.orderingKey == right.orderingKey then
    left.symbol < right.symbol
  else
    scalarLexLess left.orderingKey right.orderingKey

def uniqueBySymbol (candidates : List Candidate) : List Candidate :=
  (candidates.foldl (fun selected candidate =>
    if selected.any fun existing => existing.symbol == candidate.symbol then
      selected
    else
      candidate :: selected) []).reverse

private def uniqueBySymbolFastGo (candidates : List Candidate) (seen : Std.HashSet Nat)
    (selected : List Candidate) : List Candidate :=
  match candidates with
  | [] => selected.reverse
  | candidate :: rest =>
    if seen.contains candidate.symbol then
      uniqueBySymbolFastGo rest seen selected
    else
      uniqueBySymbolFastGo rest (seen.insert candidate.symbol) (candidate :: selected)

private theorem uniqueBySymbolFastGo_eq (candidates selected : List Candidate)
    (seen : Std.HashSet Nat)
    (hseen : ∀ k, seen.contains k = selected.any (fun existing => existing.symbol == k)) :
    uniqueBySymbolFastGo candidates seen selected =
      (candidates.foldl (fun acc candidate =>
        if acc.any fun existing => existing.symbol == candidate.symbol then
          acc
        else
          candidate :: acc) selected).reverse := by
  induction candidates generalizing selected seen with
  | nil => rfl
  | cons candidate rest ih =>
    rw [uniqueBySymbolFastGo, List.foldl_cons, hseen candidate.symbol]
    cases selected.any (fun existing => existing.symbol == candidate.symbol)
    · simp only [Bool.false_eq_true, ↓reduceIte]
      apply ih
      intro k
      simp [Std.HashSet.contains_insert, hseen k]
    · simp only [↓reduceIte]
      exact ih selected seen hseen

private def uniqueBySymbolFast (candidates : List Candidate) : List Candidate :=
  uniqueBySymbolFastGo candidates {} []

@[csimp] private theorem uniqueBySymbol_eq_fast : @uniqueBySymbol = @uniqueBySymbolFast := by
  funext candidates
  symm
  exact uniqueBySymbolFastGo_eq candidates [] {} (by simp)

/-- Reflexive form of `precedes` for the merge sort. Duplicate symbols are
    removed before sorting, so the equal-key symbol tie is total there. -/
def precedesOrEqual (left right : Candidate) : Bool :=
  if left.orderingKey == right.orderingKey then
    left.symbol <= right.symbol
  else
    scalarLexLess left.orderingKey right.orderingKey

def sortByOrderingKey (candidates : List Candidate) : List Candidate :=
  candidates.mergeSort precedesOrEqual

/-- Compute the emission order first and suppress existing globals afterwards.
    `emitNominal` is independent: it is true exactly when no nominal type for
    the companion already exists in the KIR arena. -/
def synthesisPlan (references : List Candidate) (existingGlobals existingNominals : List Nat) :
    List PlanEntry :=
  let ordered := sortByOrderingKey (uniqueBySymbol (references.filter eligible))
  ordered.filterMap fun candidate =>
    if existingGlobals.contains candidate.symbol then
      none
    else
      some ⟨candidate.symbol, !existingNominals.contains candidate.symbol⟩

private def synthesisPlanFast (references : List Candidate)
    (existingGlobals existingNominals : List Nat) : List PlanEntry :=
  let globalSet := Std.HashSet.ofList existingGlobals
  let nominalSet := Std.HashSet.ofList existingNominals
  let ordered := sortByOrderingKey (uniqueBySymbol (references.filter eligible))
  ordered.filterMap fun candidate =>
    if globalSet.contains candidate.symbol then
      none
    else
      some ⟨candidate.symbol, !nominalSet.contains candidate.symbol⟩

@[csimp] private theorem synthesisPlan_eq_fast : @synthesisPlan = @synthesisPlanFast := by
  funext references existingGlobals existingNominals
  simp only [synthesisPlan, synthesisPlanFast]
  congr 1
  funext candidate
  simp

def encodePlan (entries : List PlanEntry) : List UInt64 :=
  entries.flatMap fun entry =>
    [UInt64.ofNat entry.symbol, if entry.emitNominal then 1 else 0]

private def candidateOf (symbol : Nat) (orderingKey : List Nat) : Candidate :=
  ⟨symbol, true, true, false, false, .classNominal, true, orderingKey⟩

private def keyOf (text : String) : List Nat :=
  text.toList.map Char.toNat

theorem unreferenced_companion_is_not_synthesized :
    synthesisPlan [] [] [] = [] := by
  decide +kernel

theorem duplicate_references_are_synthesized_once :
    synthesisPlan [candidateOf 7 (keyOf "pkg.Owner.Companion"), candidateOf 7 (keyOf "pkg.Owner.Companion")] [] [] =
      [⟨7, true⟩] := by
  decide +kernel

theorem fq_name_order_controls_generation_order :
    synthesisPlan [candidateOf 9 (keyOf "z.Owner.Companion"), candidateOf 4 (keyOf "a.Owner.Companion")] [] [] =
      [⟨4, true⟩, ⟨9, true⟩] := by
  simp +decide [synthesisPlan, sortByOrderingKey, uniqueBySymbol, eligible, candidateOf, keyOf]

theorem equal_fq_names_use_symbol_order_as_deterministic_tie_break :
    synthesisPlan [candidateOf 9 (keyOf "a.Owner.Companion"), candidateOf 4 (keyOf "a.Owner.Companion")] [] [] =
      [⟨4, true⟩, ⟨9, true⟩] := by
  simp +decide [synthesisPlan, sortByOrderingKey, uniqueBySymbol, eligible, candidateOf, keyOf]

theorem expect_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, true, false, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  decide +kernel

theorem external_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, true, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  decide +kernel

theorem non_object_is_not_synthesized :
    synthesisPlan [⟨7, false, true, false, false, .classNominal, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  decide +kernel

theorem mismatched_owner_companion_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, false, .classNominal, false, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  decide +kernel

theorem package_owned_object_is_not_synthesized :
    synthesisPlan [⟨7, true, true, false, false, .ineligible, true, keyOf "a.Owner.Companion"⟩] [] [] = [] := by
  decide +kernel

theorem interface_and_enum_owners_are_eligible :
    synthesisPlan
      [⟨7, true, true, false, false, .interface, true, keyOf "a.Interface.Companion"⟩,
       ⟨8, true, true, false, false, .enumClass, true, keyOf "z.Enum.Companion"⟩] [] [] =
      [⟨7, true⟩, ⟨8, true⟩] := by
  simp +decide [synthesisPlan, sortByOrderingKey, uniqueBySymbol, eligible, keyOf]

theorem existing_global_suppresses_all_declarations_for_that_companion :
    synthesisPlan [candidateOf 7 (keyOf "a.Owner.Companion")] [7] [] = [] := by
  decide +kernel

theorem existing_nominal_is_reused_while_global_and_initializer_are_emitted :
    synthesisPlan [candidateOf 7 (keyOf "a.Owner.Companion")] [] [7] = [⟨7, false⟩] := by
  decide +kernel

theorem eligibility_gate_matches_reference_shape (candidate : Candidate)
    (h : eligible candidate = true) :
    candidate.isObject = true ∧ candidate.isSynthetic = true ∧
      candidate.isExpect = false ∧ candidate.isExternal = false ∧
      candidate.ownerCompanionMatches = true := by
  cases candidate
  rename_i symbol isObject isSynthetic isExpect isExternal ownerKind ownerCompanionMatches orderingKey
  cases isObject <;> cases isSynthetic <;> cases isExpect <;> cases isExternal <;> cases ownerCompanionMatches <;>
    simp [eligible] at h ⊢

end ParserProofs.SyntheticCompanionInitialization
