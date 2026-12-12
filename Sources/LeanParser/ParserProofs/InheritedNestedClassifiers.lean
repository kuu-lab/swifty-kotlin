import ParserProofs.GeneratedEnumCodes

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

section instances

private def cand (symbol kind parent expect actual visibility accessible : Nat) : ClassifierCandidate :=
  ⟨symbol, kind, some parent, expect != 0, actual != 0, visibility, accessible != 0⟩

private def owner (symbol : Nat) (supers : List (Nat × Nat)) (candidates : List ClassifierCandidate) : OwnerFacts :=
  ⟨symbol, supers, candidates⟩

private def lookupOf (entries : List OwnerFacts) (symbol : Nat) : Option OwnerFacts :=
  entries.find? (·.symbol == symbol)

private def cls (symbol : Nat) : Nat × Nat := (symbol, kindClass)
private def iface (symbol : Nat) : Nat × Nat := (symbol, kindInterface)

-- A public nested class in the direct superclass is found in the first tier.
theorem direct_superclass_match_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [] [cand 300 kindClass 200 0 0 visibilityPublic 1]
    ]) 100 10 = [300] := by
  native_decide

-- The nearest tier wins: the superclass's own match shadows the deeper
-- grandparent match for the same nested name.
theorem nearest_tier_shadows_deeper_match_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [cls 400] [cand 300 kindClass 200 0 0 visibilityPublic 1],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [300] := by
  native_decide

-- When the nearer tier has no nested classifiers at all, the search reaches
-- the grandparent tier.
theorem empty_tiers_are_crossed_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [cls 400] [],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [500] := by
  native_decide

-- A protected nested classifier is accessible from the subclass even when
-- the external accessibility verdict is negative.
theorem protected_candidate_is_always_accessible_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [] [cand 300 kindClass 200 0 0 visibilityProtected 0]
    ]) 100 10 = [300] := by
  native_decide

-- A private candidate the use site cannot access does not match, and the
-- search continues into the owner's own supertypes.
theorem inaccessible_only_tier_continues_search_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [cls 400] [cand 300 kindClass 200 0 0 visibilityPrivate 0],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [500] := by
  native_decide

-- An expect declaration with an actual counterpart is excluded; the expect
-- declaration without one stays visible.
theorem expect_actual_filtering_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [] [
        cand 300 kindClass 200 1 1 visibilityPublic 1,
        cand 301 kindClass 200 1 0 visibilityPublic 1
      ]
    ]) 100 10 = [301] := by
  native_decide

-- Interfaces never enter the owner walk: the nested object inside an
-- interface supertype is invisible here, and the interface's own superclass
-- chain is never expanded.
theorem interface_supertypes_are_excluded_instance :
    batchSelect (lookupOf [
      owner 100 [iface 200] [],
      owner 200 [cls 400] [cand 300 kindObject 200 0 0 visibilityPublic 1],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [] := by
  native_decide

-- Within one tier, owners contribute matches in pending order, and each
-- owner's candidates keep their lookup order.
theorem same_tier_ordering_is_pending_then_lookup_order_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200, cls 400] [],
      owner 200 [] [cand 300 kindClass 200 0 0 visibilityPublic 1, cand 301 kindClass 200 0 0 visibilityPublic 1],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [300, 301, 500] := by
  native_decide

-- A diamond re-encounter of the same owner is deduplicated: the second
-- occurrence is skipped, so its match appears exactly once even though the
-- owner is pending through two paths.
theorem repeated_owner_is_visited_once_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200, cls 300] [],
      owner 200 [cls 400] [],
      owner 300 [cls 400] [],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]) 100 10 = [500] := by
  native_decide

-- A cycle back into the enclosing class does not loop and does not treat
-- the enclosing class as an owner.
theorem cyclic_hierarchy_terminates_without_self_match_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [cand 150 kindClass 100 0 0 visibilityPublic 1],
      owner 200 [cls 100] []
    ]) 100 10 = [] := by
  native_decide

-- Non-classifier kinds (type aliases, functions) and candidates parented by
-- a different owner are not matches.
theorem wrong_kind_and_foreign_parent_are_not_matches_instance :
    batchSelect (lookupOf [
      owner 100 [cls 200] [],
      owner 200 [] [
        cand 300 kindTypeAlias 200 0 0 visibilityPublic 1,
        cand 301 kindClass 999 0 0 visibilityPublic 1
      ]
    ]) 100 10 = [] := by
  native_decide

-- The iterated step function the host drives agrees with the batch
-- specification: seeding the first tier from the enclosing expansion and
-- threading scanTier outcomes forward selects the same first visible tier.
theorem iterated_step_agrees_with_batch_instance :
    let entries := [
      owner 100 [cls 200] [],
      owner 200 [cls 400] [cand 300 kindClass 200 0 0 visibilityPrivate 0],
      owner 400 [] [cand 500 kindClass 400 0 0 visibilityPublic 1]
    ]
    let lookup := lookupOf entries
    let seed := owner 100 [cls 200] []
    let tier1 := scanTier [seed] [] [] []
    let tier2Owners := tier1.nextOwners.filterMap lookup
    let tier2 := scanTier tier2Owners tier1.visited [] []
    let tier3Owners := tier2.nextOwners.filterMap lookup
    let tier3 := scanTier tier3Owners tier2.visited [] []
    tier1.found = [] ∧
      tier2.found = [] ∧
        tier3.found = batchSelect lookup 100 10 ∧
          tier3.found = [500] := by
  native_decide

end instances

section lemmas

theorem mem_classSupertypesOf {owner : OwnerFacts} {target : Nat}
    (membership : target ∈ classSupertypesOf owner) :
    ∃ superKind, (target, superKind) ∈ owner.supers ∧ superKind = kindClass := by
  simp only [classSupertypesOf, List.mem_map, List.mem_filter] at membership
  rcases membership with ⟨⟨superSymbol, superKind⟩, ⟨inSupers, kindIsClass⟩, fstEq⟩
  change superSymbol = target at fstEq
  subst fstEq
  exact ⟨superKind, inSupers, beq_iff_eq.mp kindIsClass⟩

theorem eligibleCandidate_typeKind {owner : Nat} {candidate : ClassifierCandidate}
    (eligible : eligibleCandidate owner candidate = true) :
    isTypeKind candidate.kind = true := by
  simp only [eligibleCandidate, Bool.and_eq_true] at eligible
  exact eligible.1.1

theorem accessibleCandidate_of_protected {candidate : ClassifierCandidate}
    (visibility : candidate.visibility = visibilityProtected) :
    accessibleCandidate candidate = true := by
  simp [accessibleCandidate, visibility]

theorem scanTier_preserves_visited_membership (owners : List OwnerFacts) (visited nextOwners found : List Nat)
    (symbol : Nat) (inside : symbol ∈ visited) :
    symbol ∈ (scanTier owners visited nextOwners found).visited := by
  induction owners generalizing visited nextOwners found with
  | nil => simpa [scanTier] using inside
  | cons owner rest ih =>
    simp only [scanTier]
    split
    · next => exact ih _ _ _ inside
    · next => exact ih _ _ _ (List.mem_cons_of_mem owner.symbol inside)

theorem scanTier_marks_fresh_owner_visited (owners : List OwnerFacts) (visited nextOwners found : List Nat)
    (owner : OwnerFacts) (rest : List OwnerFacts)
    (shape : owners = owner :: rest) :
    owner.symbol ∈ (scanTier owners visited nextOwners found).visited := by
  subst shape
  simp only [scanTier]
  split
  · next seen =>
    exact scanTier_preserves_visited_membership rest visited nextOwners found owner.symbol seen
  · next =>
    exact scanTier_preserves_visited_membership rest (owner.symbol :: visited) _ _
      owner.symbol List.mem_cons_self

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
  induction owners generalizing visited nextOwners found with
  | nil =>
    simp only [scanTier] at membership
    exact Or.inl membership
  | cons owner rest ih =>
    simp only [scanTier] at membership
    split at membership
    · next =>
      rcases ih _ _ _ membership with inl | inr
      · exact Or.inl inl
      · rcases inr with ⟨owner', owner'_mem, candidate, cand_mem, sym, elig, acc⟩
        exact Or.inr ⟨owner', List.mem_cons_of_mem owner owner'_mem, candidate, cand_mem, sym, elig, acc⟩
    · next =>
      rcases ih _ _ _ membership with inl | inr
      · simp only [List.mem_append, List.mem_map] at inl
        rcases inl with inl | ⟨cand', cand'_mem, sym⟩
        · exact Or.inl inl
        · refine Or.inr ⟨owner, List.mem_cons_self, cand', ?_, sym, ?_, ?_⟩
          · simp only [List.mem_filter] at cand'_mem
            exact cand'_mem.1.1
          · simp only [List.mem_filter] at cand'_mem
            exact cand'_mem.1.2
          · simp only [List.mem_filter] at cand'_mem
            exact cand'_mem.2
      · rcases inr with ⟨owner', owner'_mem, candidate, cand_mem, sym, elig, acc⟩
        exact Or.inr ⟨owner', List.mem_cons_of_mem owner owner'_mem, candidate, cand_mem, sym, elig, acc⟩

end lemmas

end ParserProofs.InheritedNestedClassifiers
