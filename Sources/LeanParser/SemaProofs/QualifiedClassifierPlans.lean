import ParserProofs.GeneratedEnumCodes

section

set_option warningAsError true

/-!
# Inherited nested classifier tier selection

Models the tier-by-tier superclass walk of
`CallTypeChecker+InheritedNestedClassConstructors.inheritedNestedClassifiers`:
starting from the class-kinded direct supertypes of the enclosing class,
each hierarchy tier is scanned in order for nested classifiers of the target
name, and the first tier that yields at least one accessible match wins.

The host drives the outer loop one tier at a time so lazy metadata loading
and per-owner lookups happen exactly for the owners the walk reaches; this
file owns every selection decision:

- only class-kinded supertypes become pending owners (`classSupertypesOf`
  filters interfaces and other kinds out entirely, matching the host's
  `.class` filter),
- a candidate must be a class-like kind, be parented by the scanning owner,
  and — when it is an expect declaration — have no actual counterpart,
- protected candidates are always accessible; other candidates use the
  externally computed accessibility fact,
- an owner whose eligible candidates are all inaccessible (or absent) does
  not stop the search: its own class supertypes join the next tier,
- owners are visited at most once in first-encounter order (`visited` starts
  with the enclosing class), and matches accumulate in pending order with
  each owner's candidates in lookup order.

`scanTier` is the step function the host invokes per tier. `selectLoop` and
`batchSelect` are the whole-walk specification over a fact lookup; the
instance theorems pin the agreement between the iterated step and the batch
specification, so the host's tier-by-tier iteration composes into the rule
"the first tier with a visible match wins".
-/

namespace ParserProofs.InheritedNestedClassifiers

open ParserProofs.GeneratedEnumCodes

/-- Symbol kind codes, mirroring the `SymbolKind` declaration order on the
Swift transport side. -/
def kindPackage : Nat := symbolKindPackage
def kindClass : Nat := symbolKindClass
def kindInterface : Nat := symbolKindInterface
def kindObject : Nat := symbolKindObject
def kindEnumClass : Nat := symbolKindEnumClass
def kindAnnotationClass : Nat := symbolKindAnnotationClass
def kindTypeAlias : Nat := symbolKindTypeAlias
def kindFunction : Nat := symbolKindFunction
def kindConstructor : Nat := symbolKindConstructor
def kindProperty : Nat := symbolKindProperty
def kindField : Nat := symbolKindField
def kindBackingField : Nat := symbolKindBackingField
def kindTypeParameter : Nat := symbolKindTypeParameter
def kindValueParameter : Nat := symbolKindValueParameter
def kindLocal : Nat := symbolKindLocal
def kindLabel : Nat := symbolKindLabel

/-- Visibility codes, mirroring the raw values of the Swift `Visibility`
enum. -/
def visibilityPublic : Nat := swiftVisibilityPublic
def visibilityPrivate : Nat := swiftVisibilityPrivate
def visibilityInternal : Nat := swiftVisibilityInternal
def visibilityProtected : Nat := swiftVisibilityProtected

/-- One nested classifier candidate as seen at the owner's fqName lookup.
`parent` is the raw parent symbol value, or `none` when the symbol table has
no parent link; `externallyAccessible` is the visibility checker's verdict
the host uses for non-protected candidates. -/
structure ClassifierCandidate where
  symbol : Nat
  kind : Nat
  parent : Option Nat
  expectDeclaration : Bool
  hasActual : Bool
  visibility : Nat
  externallyAccessible : Bool
  deriving DecidableEq, Repr

/-- Per-owner facts for one tier. `supers` holds the owner's direct
supertype symbols paired with their symbol kinds in declaration order, of
any kind; the class-kind filter is part of the selection rule. -/
structure OwnerFacts where
  symbol : Nat
  supers : List (Nat × Nat)
  candidates : List ClassifierCandidate
  deriving DecidableEq, Repr

/-- Constructor-callable classifier kinds: interfaces are deliberately
absent, matching the host's `typeKinds` set. -/
def typeKinds : List Nat := [kindClass, kindEnumClass, kindAnnotationClass, kindObject]

def isTypeKind (kind : Nat) : Bool :=
  typeKinds.contains kind

/-- The host's candidate filter: class-like kind, declared directly in the
scanning owner, and not an expect declaration superseded by its actual. -/
def eligibleCandidate (ownerSymbol : Nat) (candidate : ClassifierCandidate) : Bool :=
  isTypeKind candidate.kind &&
  candidate.parent == some ownerSymbol &&
  (!candidate.expectDeclaration || !candidate.hasActual)

/-- Protected nested classifiers are visible to subclasses by construction;
all other candidates defer to the externally computed accessibility fact. -/
def accessibleCandidate (candidate : ClassifierCandidate) : Bool :=
  candidate.visibility == visibilityProtected || candidate.externallyAccessible

/-- Class-kinded direct supertype symbols of one owner, in declaration
order. The host drops supertypes whose symbols are missing entirely; the
transport encodes those with a non-class kind, so the filter matches. -/
def classSupertypesOf (owner : OwnerFacts) : List Nat :=
  (owner.supers.filter fun pair => pair.2 == kindClass).map Prod.fst

structure TierOutcome where
  visited : List Nat
  nextOwners : List Nat
  found : List Nat
  deriving DecidableEq, Repr

/-- One tier of the walk over inline per-owner facts. Owners already in
`visited` are skipped in first-encounter order without expansion; each
fresh owner contributes its accessible eligible candidates to `found`, and —
only when it produced none — its class supertypes to the next tier's
pending list. -/
def scanTier :
    List OwnerFacts → List Nat → List Nat → List Nat → TierOutcome
  | [], visited, nextOwners, found =>
    ⟨visited, nextOwners, found⟩
  | owner :: rest, visited, nextOwners, found =>
    if owner.symbol ∈ visited then
      scanTier rest visited nextOwners found
    else
      let accessible :=
        (owner.candidates.filter (eligibleCandidate owner.symbol)).filter accessibleCandidate
      let found' := found ++ accessible.map ClassifierCandidate.symbol
      let nextOwners' :=
        if accessible.isEmpty then
          nextOwners ++ classSupertypesOf owner
        else
          nextOwners
      scanTier rest (owner.symbol :: visited) nextOwners' found'

/-- One tier of the walk over owner symbols, resolving facts through
`lookup`. Owners without facts are marked visited and skipped without
expansion, like the host's `continue` on a missing symbol. -/
def scanTierById (lookup : Nat → Option OwnerFacts) :
    List Nat → List Nat → List Nat → List Nat → TierOutcome
  | [], visited, nextOwners, found =>
    ⟨visited, nextOwners, found⟩
  | owner :: rest, visited, nextOwners, found =>
    if owner ∈ visited then
      scanTierById lookup rest visited nextOwners found
    else
      match lookup owner with
      | none =>
        scanTierById lookup rest (owner :: visited) nextOwners found
      | some facts =>
        let accessible :=
          (facts.candidates.filter (eligibleCandidate facts.symbol)).filter accessibleCandidate
        let found' := found ++ accessible.map ClassifierCandidate.symbol
        let nextOwners' :=
          if accessible.isEmpty then
            nextOwners ++ classSupertypesOf facts
          else
            nextOwners
        scanTierById lookup rest (owner :: visited) nextOwners' found'

/-- Tier loop of the whole-walk specification: stop at the first tier with
at least one match, otherwise continue from the accumulated next owners.
The fuel parameter exists only for totality — every continuing tier visits
at least one fresh owner, so the host's unbounded iteration terminates
whenever the hierarchy is finite; the instances never come close. -/
def selectLoop (lookup : Nat → Option OwnerFacts) (pending visited : List Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    match pending with
    | [] => []
    | _ =>
      let outcome := scanTierById lookup pending visited [] []
      if outcome.found.isEmpty then
        selectLoop lookup outcome.nextOwners outcome.visited fuel
      else
        outcome.found

/-- Whole-walk specification mirroring the host entry point: the initial
pending list is the enclosing class's class-kinded supertypes, and `visited`
starts with the enclosing symbol so cyclic hierarchies cannot re-enter it. -/
def batchSelect (lookup : Nat → Option OwnerFacts) (enclosing : Nat) (fuel : Nat) : List Nat :=
  match lookup enclosing with
  | none => []
  | some facts =>
    selectLoop lookup (classSupertypesOf facts) [enclosing] fuel

section theorems

theorem direct_superclass_match
    (lookup : Nat → Option OwnerFacts) (enclosing superSymbol : Nat)
    (encFacts superFacts : OwnerFacts) (fuel : Nat)
    (hEnc : lookup enclosing = some encFacts)
    (hSupers : classSupertypesOf encFacts = [superSymbol])
    (hNe : superSymbol ≠ enclosing)
    (hSuper : lookup superSymbol = some superFacts)
    (hSym : superFacts.symbol = superSymbol)
    (hNonEmpty :
      ((superFacts.candidates.filter (eligibleCandidate superSymbol)).filter accessibleCandidate) ≠ []) :
    batchSelect lookup enclosing (fuel + 1) =
      ((superFacts.candidates.filter (eligibleCandidate superSymbol)).filter accessibleCandidate).map
        ClassifierCandidate.symbol := by
  unfold batchSelect
  rw [hEnc]
  dsimp only
  rw [hSupers]
  unfold selectLoop
  simp only [scanTierById, List.mem_singleton, hNe, ↓reduceIte, hSuper, hSym, List.nil_append]
  cases hAcc : (superFacts.candidates.filter (eligibleCandidate superSymbol)).filter accessibleCandidate with
  | nil => exact absurd hAcc hNonEmpty
  | cons head tail => simp

theorem nearest_tier_shadows_deeper_match
    (lookup : Nat → Option OwnerFacts) (pending visited : List Nat) (fuel : Nat)
    (hPending : pending ≠ [])
    (hFound : (scanTierById lookup pending visited [] []).found ≠ []) :
    selectLoop lookup pending visited (fuel + 1) =
      (scanTierById lookup pending visited [] []).found := by
  cases pending with
  | nil => exact absurd rfl hPending
  | cons head tail =>
    unfold selectLoop
    cases hOut : (scanTierById lookup (head :: tail) visited [] []).found with
    | nil => exact absurd hOut hFound
    | cons _ _ => simp [hOut]

theorem empty_tiers_are_crossed
    (lookup : Nat → Option OwnerFacts) (pending visited : List Nat) (fuel : Nat)
    (hPending : pending ≠ [])
    (hEmpty : (scanTierById lookup pending visited [] []).found = []) :
    selectLoop lookup pending visited (fuel + 1) =
      selectLoop lookup
        (scanTierById lookup pending visited [] []).nextOwners
        (scanTierById lookup pending visited [] []).visited fuel := by
  cases pending with
  | nil => exact absurd rfl hPending
  | cons head tail =>
    simp [selectLoop, hEmpty]

theorem protected_candidate_is_always_accessible (candidate : ClassifierCandidate)
    (hProt : candidate.visibility = visibilityProtected) :
    accessibleCandidate candidate = true := by
  simp [accessibleCandidate, hProt]

theorem inaccessible_only_tier_continues_search
    (lookup : Nat → Option OwnerFacts) (ownerSymbol : Nat) (facts : OwnerFacts)
    (rest visited nextOwners found : List Nat)
    (hFresh : ownerSymbol ∉ visited)
    (hLookup : lookup ownerSymbol = some facts)
    (hNoAcc :
      (facts.candidates.filter (eligibleCandidate facts.symbol)).filter accessibleCandidate = []) :
    scanTierById lookup (ownerSymbol :: rest) visited nextOwners found =
      scanTierById lookup rest (ownerSymbol :: visited) (nextOwners ++ classSupertypesOf facts) found := by
  simp [scanTierById, hFresh, hLookup, hNoAcc]

theorem expect_actual_filtering_excludes_actualized
    (ownerSymbol : Nat) (candidate : ClassifierCandidate)
    (hExpect : candidate.expectDeclaration = true)
    (hActual : candidate.hasActual = true) :
    eligibleCandidate ownerSymbol candidate = false := by
  simp [eligibleCandidate, hExpect, hActual]

theorem expect_without_actual_stays_eligible
    (ownerSymbol : Nat) (candidate : ClassifierCandidate)
    (hKind : isTypeKind candidate.kind = true)
    (hParent : candidate.parent = some ownerSymbol)
    (hNoActual : candidate.hasActual = false) :
    eligibleCandidate ownerSymbol candidate = true := by
  simp [eligibleCandidate, hKind, hParent, hNoActual]

theorem interface_supertypes_are_excluded (owner : OwnerFacts)
    (hNoClass : ∀ pair ∈ owner.supers, pair.2 ≠ kindClass) :
    classSupertypesOf owner = [] := by
  unfold classSupertypesOf
  have hEmpty : owner.supers.filter (fun pair => pair.2 == kindClass) = [] := by
    rw [List.filter_eq_nil_iff]
    intro pair hp
    simp [hNoClass pair hp]
  simp [hEmpty]

theorem same_tier_ordering_is_pending_then_lookup_order
    (owner : OwnerFacts) (rest : List OwnerFacts) (visited nextOwners found : List Nat)
    (hFresh : owner.symbol ∉ visited) :
    let accessible := (owner.candidates.filter (eligibleCandidate owner.symbol)).filter accessibleCandidate
    scanTier (owner :: rest) visited nextOwners found =
      scanTier rest (owner.symbol :: visited)
        (if accessible.isEmpty then nextOwners ++ classSupertypesOf owner else nextOwners)
        (found ++ accessible.map ClassifierCandidate.symbol) := by
  simp [scanTier, hFresh]

theorem repeated_owner_is_visited_once
    (lookup : Nat → Option OwnerFacts) (owner : Nat) (rest visited nextOwners found : List Nat)
    (hVisited : owner ∈ visited) :
    scanTierById lookup (owner :: rest) visited nextOwners found =
      scanTierById lookup rest visited nextOwners found := by
  simp [scanTierById, hVisited]

theorem cyclic_hierarchy_terminates_without_self_match
    (lookup : Nat → Option OwnerFacts) (enclosing : Nat) (visited : List Nat) (fuel : Nat)
    (hVisited : enclosing ∈ visited) :
    selectLoop lookup [enclosing] visited (fuel + 1) = [] := by
  simp [selectLoop, scanTierById, hVisited]
  cases fuel <;> rfl

theorem wrong_kind_and_foreign_parent_are_not_matches
    (ownerSymbol : Nat) (candidate : ClassifierCandidate)
    (hInvalid : isTypeKind candidate.kind = false ∨ candidate.parent ≠ some ownerSymbol) :
    eligibleCandidate ownerSymbol candidate = false := by
  rcases hInvalid with h | h <;> simp [eligibleCandidate, h]

theorem iterated_step_agrees_with_batch
    (lookup : Nat → Option OwnerFacts) (owners : List OwnerFacts)
    (visited nextOwners found : List Nat)
    (hLookup : ∀ o ∈ owners, lookup o.symbol = some o) :
    scanTier owners visited nextOwners found =
      scanTierById lookup (owners.map OwnerFacts.symbol) visited nextOwners found := by
  induction owners generalizing visited nextOwners found with
  | nil => rfl
  | cons owner rest ih =>
    have hHead : lookup owner.symbol = some owner := hLookup owner (by simp)
    have hRest : ∀ o ∈ rest, lookup o.symbol = some o := fun o ho => hLookup o (by simp [ho])
    simp only [List.map_cons, scanTier, scanTierById]
    by_cases hMem : owner.symbol ∈ visited
    · simp only [hMem, ↓reduceIte]
      exact ih visited nextOwners found hRest
    · simp only [hMem, ↓reduceIte, hHead]
      exact ih (owner.symbol :: visited) _ _ hRest

end theorems

section lemmas

theorem mem_classSupertypesOf {owner : OwnerFacts} {target : Nat}
    (membership : target ∈ classSupertypesOf owner) :
    ∃ superKind, (target, superKind) ∈ owner.supers ∧ superKind = kindClass := by
  grind [classSupertypesOf]

theorem eligibleCandidate_typeKind {owner : Nat} {candidate : ClassifierCandidate}
    (eligible : eligibleCandidate owner candidate = true) :
    isTypeKind candidate.kind = true := by
  grind [eligibleCandidate]

theorem accessibleCandidate_of_protected {candidate : ClassifierCandidate}
    (visibility : candidate.visibility = visibilityProtected) :
    accessibleCandidate candidate = true := by
  simp [accessibleCandidate, visibility]

theorem scanTier_preserves_visited_membership (owners : List OwnerFacts) (visited nextOwners found : List Nat)
    (symbol : Nat) (inside : symbol ∈ visited) :
    symbol ∈ (scanTier owners visited nextOwners found).visited := by
  induction owners generalizing visited nextOwners found <;> grind [scanTier]

theorem scanTier_marks_fresh_owner_visited (owners : List OwnerFacts) (visited nextOwners found : List Nat)
    (owner : OwnerFacts) (rest : List OwnerFacts)
    (shape : owners = owner :: rest) :
    owner.symbol ∈ (scanTier owners visited nextOwners found).visited := by
  subst shape
  grind [scanTier, scanTier_preserves_visited_membership]

/-- Every symbol scanTier appends to `found` is an accessible, eligible
candidate of one of the tier's owners: the walk never invent matches, so a
host-side encoding fault cannot smuggle in a foreign symbol. -/
theorem scanTier_found_is_accessible_eligible
    (owners : List OwnerFacts) (visited nextOwners found : List Nat) (symbol : Nat)
    (membership : symbol ∈ (scanTier owners visited nextOwners found).found) :
    symbol ∈ found ∨
      ∃ owner ∈ owners, ∃ candidate ∈ owner.candidates,
        candidate.symbol = symbol ∧
          eligibleCandidate owner.symbol candidate = true ∧
            accessibleCandidate candidate = true := by
  induction owners generalizing visited nextOwners found <;> grind [scanTier]

end lemmas

end ParserProofs.InheritedNestedClassifiers

end

section

set_option warningAsError true

/-!
# Nested-classifier companion `invoke` target planning

This module models the selection rule used by qualified nested-classifier
calls such as `Owner.Nested(...)`. Three receiver slots are considered in
source priority order:

1. the nested object itself, when the classifier is an object,
2. the hidden `$CompanionBlocks` object,
3. the source companion object.

The host keeps all symbol-table queries lazy: it asks Lean for the ordered
present slots, then probes one slot at a time and stops at the first slot
whose collected `invoke` members include at least one `operator` candidate.
Only after that point does it run the existing visibility classifier. Lean
also owns the terminal visibility decision: visible candidates proceed to
overload resolution, an invisible-only first candidate set produces exactly
one visibility diagnostic and stops the call, and a fully dropped candidate
set produces no target without considering later receiver slots.
-/

namespace ParserProofs.NestedClassifierCompanionInvoke

def modeSlots : Nat := 0
def modeOperators : Nat := 1
def modeVisibility : Nat := 2

def slotObjectSelf : Nat := 0
def slotCompanionBlock : Nat := 1
def slotCompanion : Nat := 2

def statusVisible : Nat := 0
def statusInvisible : Nat := 1
def statusDropped : Nat := 2

def actionProceed : Nat := 0
def actionVisibilityError : Nat := 1
def actionEmptyAfterVisibility : Nat := 2

/-- Presence facts for the three receiver slots. The host computes these
facts eagerly, exactly as the previous array literal did; candidate lookup
remains per-slot and lazy. -/
structure SlotPresence where
  objectSelf : Bool
  companionBlock : Bool
  companion : Bool
  deriving DecidableEq, Repr

/-- The priority order required by the qualified nested-classifier call
rule. Duplicated receiver symbols are deliberately not coalesced: the old
implementation probed duplicate slots in separate iterations. -/
def slotOrder : List Nat := [slotObjectSelf, slotCompanionBlock, slotCompanion]

/-- Present receiver slots in priority order. -/
def presentSlots (presence : SlotPresence) : List Nat :=
  (if presence.objectSelf then [slotObjectSelf] else []) ++
    (if presence.companionBlock then [slotCompanionBlock] else []) ++
    (if presence.companion then [slotCompanion] else [])

/-- Indexes of operator `invoke` candidates, preserving lookup order. -/
def operatorIndices (operators : List Bool) : List Nat :=
  (List.range operators.length).filter fun index => operators.getD index false

/-- Indexes whose externally computed visibility disposition is `status`. -/
def indicesWithStatus (statuses : List Nat) (status : Nat) : List Nat :=
  (List.range statuses.length).filter fun index => statuses.getD index statusDropped == status

structure VisibilityPlan where
  action : Nat
  firstInvisibleIndex : Nat
  visibleIndices : List Nat
  invisibleIndices : List Nat
  deriving DecidableEq, Repr

/-- The terminal action for the first slot with operator candidates. -/
def visibilityAction (visible invisible : List Nat) : Nat :=
  if visible.isEmpty then
    if invisible.isEmpty then actionEmptyAfterVisibility else actionVisibilityError
  else
    actionProceed

/-- Partition operator candidates by visibility while retaining the original
candidate order in each partition. `dropped` candidates model declarations
that the existing visibility filter discards before producing either output
(hidden compatibility factories or missing symbols). -/
def planVisibility (statuses : List Nat) : VisibilityPlan :=
  let visible := indicesWithStatus statuses statusVisible
  let invisible := indicesWithStatus statuses statusInvisible
  let firstInvisible := match invisible with
    | [] => statuses.length
    | index :: _ => index
  {
    action := visibilityAction visible invisible
    firstInvisibleIndex := firstInvisible
    visibleIndices := visible
    invisibleIndices := invisible
  }

/-- Facts for one receiver slot in the whole-search specification. -/
structure SlotProbe where
  present : Bool
  operators : List Bool
  deriving DecidableEq, Repr

/-- A slot stops receiver probing only when it exists and yields at least
one operator `invoke` candidate. Visibility is intentionally irrelevant at
this stage. -/
def stopsAtSlot (probe : SlotProbe) : Bool :=
  probe.present && !(operatorIndices probe.operators).isEmpty

/-- Whole-search specification over an ordered slot list. The host's loop is
the iterative realization of this specification; later slots are never
queried after the first `some` result. -/
def firstOperatorSlot (probe : Nat → SlotProbe) (order : List Nat) : Option Nat :=
  order.find? fun slot => stopsAtSlot (probe slot)

theorem presentSlots_strictly_ordered (presence : SlotPresence) :
    (presentSlots presence).Pairwise (· < ·) := by
  cases presence with
  | mk objectSelf companionBlock companion =>
    cases objectSelf <;> cases companionBlock <;> cases companion <;> decide

theorem operatorIndices_strictly_ordered (operators : List Bool) :
    (operatorIndices operators).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem indices_with_status_strictly_ordered (statuses : List Nat) (status : Nat) :
    (indicesWithStatus statuses status).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem mem_operatorIndices_iff (operators : List Bool) (index : Nat) :
    index ∈ operatorIndices operators ↔ index < operators.length ∧ operators.getD index false = true := by
  simp [operatorIndices]

theorem mem_indicesWithStatus_iff (statuses : List Nat) (status index : Nat) :
    index ∈ indicesWithStatus statuses status ↔
      index < statuses.length ∧ statuses.getD index statusDropped = status := by
  simp [indicesWithStatus]

theorem visibility_error_requires_no_visible_and_an_invisible
    (visible invisible : List Nat)
    (noVisible : visible = [])
    (hasInvisible : invisible ≠ []) :
    visibilityAction visible invisible = actionVisibilityError := by
  simp [visibilityAction, noVisible, hasInvisible]

theorem visible_candidates_proceed_even_with_invisible_tail
    (visible invisible : List Nat)
    (hasVisible : visible ≠ []) :
    visibilityAction visible invisible = actionProceed := by
  simp [visibilityAction, hasVisible]

theorem presentSlots_sublist_slotOrder (presence : SlotPresence) :
    (presentSlots presence).Sublist slotOrder := by
  cases presence with
  | mk objectSelf companionBlock companion =>
    cases objectSelf <;> cases companionBlock <;> cases companion <;>
      simp [presentSlots, slotOrder]

theorem companion_block_precedes_companion (objectSelf : Bool) :
    presentSlots { objectSelf := objectSelf, companionBlock := true, companion := true } =
      (if objectSelf then [slotObjectSelf] else []) ++ [slotCompanionBlock, slotCompanion] := by
  cases objectSelf <;> rfl

theorem first_operator_slot_skips_non_operator
    (probe : Nat → SlotProbe) (pre post : List Nat) (slot : Nat)
    (hSkip : ∀ s ∈ pre, stopsAtSlot (probe s) = false)
    (hHit : stopsAtSlot (probe slot) = true) :
    firstOperatorSlot probe (pre ++ slot :: post) = some slot := by
  induction pre with
  | nil =>
    simp [firstOperatorSlot, hHit]
  | cons head tail ih =>
    have hHead : stopsAtSlot (probe head) = false := hSkip head (by simp)
    have hTail : ∀ s ∈ tail, stopsAtSlot (probe s) = false := fun s hs => hSkip s (by simp [hs])
    unfold firstOperatorSlot
    simp only [List.cons_append, List.find?_cons, hHead]
    exact ih hTail

theorem stopsAtSlot_false_of_all_non_operator (present : Bool) (operators : List Bool)
    (hNone : ∀ b ∈ operators, b = false) :
    stopsAtSlot ⟨present, operators⟩ = false := by
  have hEmpty : operatorIndices operators = [] := by
    cases hOp : operatorIndices operators with
    | nil => rfl
    | cons idx _ =>
      have hMem : idx ∈ operatorIndices operators := by simp [hOp]
      rcases (mem_operatorIndices_iff operators idx).mp hMem with ⟨hLt, hTrue⟩
      have hElem : operators[idx] = false := hNone operators[idx] (List.getElem_mem hLt)
      simp [List.getD_eq_getElem?_getD, hLt, hElem] at hTrue
  simp [stopsAtSlot, hEmpty]

theorem invisible_only_visibility_plan
    (statuses : List Nat) (first : Nat) (rest : List Nat)
    (hNoVis : indicesWithStatus statuses statusVisible = [])
    (hInv : indicesWithStatus statuses statusInvisible = first :: rest) :
    (planVisibility statuses).action = actionVisibilityError ∧
      (planVisibility statuses).firstInvisibleIndex = first := by
  simp [planVisibility, visibilityAction, hNoVis, hInv]

theorem visible_visibility_plan (statuses : List Nat)
    (hVis : indicesWithStatus statuses statusVisible ≠ []) :
    (planVisibility statuses).action = actionProceed := by
  unfold planVisibility visibilityAction
  cases h : indicesWithStatus statuses statusVisible with
  | nil => exact absurd h hVis
  | cons _ _ => rfl

theorem dropped_only_visibility_plan (statuses : List Nat)
    (hDropped : ∀ s ∈ statuses, s ≠ statusVisible ∧ s ≠ statusInvisible) :
    planVisibility statuses = {
      action := actionEmptyAfterVisibility
      firstInvisibleIndex := statuses.length
      visibleIndices := []
      invisibleIndices := []
    } := by
  have hVis : indicesWithStatus statuses statusVisible = [] := by
    cases h : indicesWithStatus statuses statusVisible with
    | nil => rfl
    | cons idx _ =>
      have hMem : idx ∈ indicesWithStatus statuses statusVisible := by simp [h]
      rcases (mem_indicesWithStatus_iff statuses statusVisible idx).mp hMem with ⟨hLt, hEq⟩
      have hNe := (hDropped statuses[idx] (List.getElem_mem hLt)).1
      simp [List.getD_eq_getElem?_getD, hLt] at hEq
      exact absurd hEq hNe
  have hInv : indicesWithStatus statuses statusInvisible = [] := by
    cases h : indicesWithStatus statuses statusInvisible with
    | nil => rfl
    | cons idx _ =>
      have hMem : idx ∈ indicesWithStatus statuses statusInvisible := by simp [h]
      rcases (mem_indicesWithStatus_iff statuses statusInvisible idx).mp hMem with ⟨hLt, hEq⟩
      have hNe := (hDropped statuses[idx] (List.getElem_mem hLt)).2
      simp [List.getD_eq_getElem?_getD, hLt] at hEq
      exact absurd hEq hNe
  simp [planVisibility, visibilityAction, hVis, hInv]

def readNat (words : Array UInt64) (index : Nat) : Nat :=
  ((words[index]?).getD 0).toNat

def readBools (words : Array UInt64) (start count : Nat) : Option (List Bool) :=
  (List.range count).mapM fun offset =>
    match readNat words (start + offset) with
    | 0 => some false
    | 1 => some true
    | _ => none

def readStatuses (words : Array UInt64) (start count : Nat) : Option (List Nat) :=
  (List.range count).mapM fun offset =>
    let status := readNat words (start + offset)
    if status <= statusDropped then some status else none

def decodeSlotPresence (words : Array UInt64) : Option SlotPresence := do
  if words.size != 4 then none else
  let objectSelf ← readBools words 1 1
  let companionBlock ← readBools words 2 1
  let companion ← readBools words 3 1
  match objectSelf, companionBlock, companion with
  | [objectSelf], [companionBlock], [companion] =>
    some { objectSelf := objectSelf, companionBlock := companionBlock, companion := companion }
  | _, _, _ => none

def decodeOperatorFlags (words : Array UInt64) : Option (List Bool) := do
  if words.size < 2 then none else
  let count := readNat words 1
  if words.size != 2 + count then none else
  readBools words 2 count

def decodeVisibilityStatuses (words : Array UInt64) : Option (List Nat) := do
  if words.size < 2 then none else
  let count := readNat words 1
  if words.size != 2 + count then none else
  readStatuses words 2 count

def encodeNats (values : List Nat) : Array UInt64 :=
  values.toArray.map UInt64.ofNat

def encodeVisibilityPlan (plan : VisibilityPlan) : Array UInt64 :=
  encodeNats ([plan.action, plan.firstInvisibleIndex,
    plan.visibleIndices.length, plan.invisibleIndices.length] ++
    plan.visibleIndices ++ plan.invisibleIndices)

/-- Transport entry point. Malformed rows produce an empty array; valid slot
and operator queries may legitimately produce an empty array as their result. -/
def planWords (words : Array UInt64) : Array UInt64 :=
  if readNat words 0 = modeSlots then
    match decodeSlotPresence words with
    | none => #[]
    | some presence => encodeNats (presentSlots presence)
  else if readNat words 0 = modeOperators then
    match decodeOperatorFlags words with
    | none => #[]
    | some operators => encodeNats (operatorIndices operators)
  else if readNat words 0 = modeVisibility then
    match decodeVisibilityStatuses words with
    | none => #[]
    | some statuses => encodeVisibilityPlan (planVisibility statuses)
  else
    #[]

end ParserProofs.NestedClassifierCompanionInvoke

end

section

/-! Classifier lookup and call-path syntax for qualified type references. -/

namespace ParserProofs.QualifiedClassReference

inductive Lookup where
  | scope | packagePath | classifierPath
  deriving DecidableEq, Repr

inductive Candidate where
  | ignored | package | classifier | value | blocker
  deriving DecidableEq, Repr

inductive Decision where
  | lookupPackagePath | appendPackage | bindClassifier (index : Nat) | useValue | reject
  deriving DecidableEq, Repr

def decide (lookup : Lookup) (candidates : List Candidate) (shadowed : Bool := false) : Decision :=
  if shadowed || candidates.any (· == .value) then .useValue
  else if candidates.any (· == .blocker) then .reject
  else
    match candidates.findIdx? (· == .classifier) with
    | some index => .bindClassifier index
    | none =>
      match lookup with
      | .scope =>
        if candidates.any (· == .package) then .appendPackage else .lookupPackagePath
      | .packagePath => .appendPackage
      | .classifierPath => .reject

theorem valueShadows (lookup : Lookup) (candidates : List Candidate)
    (hasValue : candidates.any (· == .value) = true) :
    decide lookup candidates = .useValue := by
  simp [decide, hasValue]

theorem classifierWins (lookup : Lookup) (candidates : List Candidate) (index : Nat)
    (noValue : candidates.any (· == .value) = false)
    (noBlocker : candidates.any (· == .blocker) = false)
    (firstClassifier : candidates.findIdx? (· == .classifier) = some index) :
    decide lookup candidates = .bindClassifier index := by
  simp [decide, noValue, noBlocker, firstClassifier]

theorem unresolvedAfterClassifierRejects (candidates : List Candidate)
    (noValue : candidates.any (· == .value) = false)
    (unresolved : candidates.findIdx? (· == .classifier) = none) :
    decide .classifierPath candidates = .reject := by
  simp [decide, noValue, unresolved]

theorem emptyScopeUsesPackagePath :
    decide .scope [] = .lookupPackagePath := rfl

theorem shadowedRootUsesValue (candidates : List Candidate) :
    decide .scope candidates true = .useValue := rfl

end ParserProofs.QualifiedClassReference

namespace ParserProofs.TypeQualifierCallPath

inductive Step where
  | name
  | member (hasTypeArguments hasValueArguments isExplicitCall : Bool)
  | call (hasTypeArguments hasValueArguments isTypeQualifier : Bool)
  deriving DecidableEq, Repr

structure Plan where
  segmentStarts : Array Nat
  isQualified : Bool
  deriving DecidableEq, Repr

private def walk (index : Nat) (result : Plan) (hasArguments : Bool) : List Step → Option Plan
  | [] => some result
  | .member hasTypeArguments false false :: rest =>
    walk (index + 1)
      ⟨result.segmentStarts.push index, result.isQualified || hasArguments⟩ hasTypeArguments rest
  | .call hasTypeArguments false true :: rest =>
    walk (index + 1) result (hasArguments || hasTypeArguments) rest
  | _ => none

def plan : List Step → Option Plan
  | .name :: rest => walk 1 ⟨#[0], false⟩ false rest
  | _ => none

@[simp] theorem nameOnly : plan [.name] = some ⟨#[0], false⟩ := rfl

@[simp] theorem explicitMemberRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments hasValueArguments true :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem memberWithValueArgumentsRejected (hasTypeArguments isExplicitCall : Bool) (rest : List Step) :
    plan (.name :: .member hasTypeArguments true isExplicitCall :: rest) = none := rfl

@[simp] theorem ordinaryCallRejected (hasTypeArguments hasValueArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments hasValueArguments false :: rest) = none := by
  cases hasValueArguments <;> rfl

@[simp] theorem qualifierCallWithValueArgumentsRejected (hasTypeArguments : Bool) (rest : List Step) :
    plan (.name :: .call hasTypeArguments true true :: rest) = none := rfl

theorem trailingQualifierCallKeepsNamedForm (hasTypeArguments : Bool) :
    plan [.name, .member false false false, .call hasTypeArguments false true] =
      some ⟨#[0, 1], false⟩ := rfl

theorem qualifierCallWithTypeArgumentsQualifiesNextSegment (hasTypeArguments : Bool) :
    plan [.name, .call true false true, .member hasTypeArguments false false] =
      some ⟨#[0, 2], true⟩ := rfl

end ParserProofs.TypeQualifierCallPath

end
