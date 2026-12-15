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
