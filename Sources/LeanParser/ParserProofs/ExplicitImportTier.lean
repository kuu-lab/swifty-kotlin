set_option warningAsError true

namespace ParserProofs.ExplicitImportTier

/-- Interned-name and path components are compared only for equality, so the
core selection model represents them as abstract naturals. The runtime bridge
carries the compiler's interned numeric IDs without inspecting spellings. -/
structure ImportFact where
  path : List Nat
  aliasName : Option Nat
  isWildcard : Bool
  deriving Repr, DecidableEq

structure CandidateFact where
  fqName : List Nat
  isTopLevelNonExtensionFunction : Bool
  functionalLiteralFit : Bool
  probeViable : Bool
  deriving Repr, DecidableEq

structure Facts where
  packagePath : List Nat
  calleeName : Option Nat
  hasApplicableImplicitMembers : Bool
  hasFunctionalLiteralArgs : Bool
  imports : List ImportFact
  candidates : List CandidateFact
  deriving Repr, DecidableEq

inductive SelectionPhase where
  | structural
  | applicability
  | final
  deriving Repr, DecidableEq

def effectiveImportName (importFact : ImportFact) : Option Nat :=
  match importFact.aliasName with
  | some name => some name
  | none => importFact.path.getLast?

/-- Only a non-wildcard import whose exposed name is the callee participates in
the explicit-import tier. In particular, a wildcard import never creates this
priority tier even when its package contains a matching declaration. -/
def contributesPath (importFact : ImportFact) (calleeName : Nat) : Bool :=
  if importFact.isWildcard then
    false
  else
    match effectiveImportName importFact with
    | some name => name == calleeName
    | none => false

def explicitImportPaths (imports : List ImportFact) (calleeName : Nat) : List (List Nat) :=
  imports.filterMap fun importFact =>
    if contributesPath importFact calleeName then some importFact.path else none

def isImportedCandidate (importedPaths : List (List Nat)) (candidate : CandidateFact) : Bool :=
  candidate.isTopLevelNonExtensionFunction &&
    importedPaths.any fun path => path == candidate.fqName

def isSamePackageCandidate (packagePath : List Nat) (candidate : CandidateFact) : Bool :=
  candidate.isTopLevelNonExtensionFunction && candidate.fqName.dropLast == packagePath

def importedCandidateEntries (facts : Facts) (importedPaths : List (List Nat)) :
    List (CandidateFact × Nat) :=
  facts.candidates.zipIdx.filter fun entry => isImportedCandidate importedPaths entry.1

def samePackageCandidateEntries (facts : Facts) :
    List (CandidateFact × Nat) :=
  facts.candidates.zipIdx.filter fun entry => isSamePackageCandidate facts.packagePath entry.1

def candidateInPriorityPartition (facts : Facts) (importedPaths : List (List Nat))
    (candidate : CandidateFact) : Bool :=
  isImportedCandidate importedPaths candidate || isSamePackageCandidate facts.packagePath candidate

/-- The explicit tier exists only when the overload set is exactly the explicit
import tier plus the same-package tier. Any additional member, local, nested,
extension, or otherwise unclassified candidate makes the ordinary overload set
win and disables the priority rewrite. -/
def structuralCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) :=
  if facts.hasApplicableImplicitMembers then
    none
  else
    match facts.calleeName with
    | none => none
    | some calleeName =>
      let importedPaths := explicitImportPaths facts.imports calleeName
      if importedPaths.isEmpty then
        none
      else
        let imported := importedCandidateEntries facts importedPaths
        let samePackage := samePackageCandidateEntries facts
        if imported.isEmpty || samePackage.isEmpty ||
            !(facts.candidates.all fun candidate =>
              candidateInPriorityPartition facts importedPaths candidate) then
          none
        else
          some imported

/-- Functional-literal fit is a fact produced by Swift's type-directed parameter
mapping probe. Lean performs only the tier filtering decision: without a
functional literal every imported candidate remains eligible; with one, only
candidates whose function-typed parameters accept that literal shape remain. -/
def applicabilityCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) :=
  match structuralCandidates facts with
  | none => none
  | some imported =>
    let eligible :=
      if facts.hasFunctionalLiteralArgs then
        imported.filter fun entry => entry.1.functionalLiteralFit
      else
        imported
    if eligible.isEmpty then none else some eligible

/-- Swift's overload probe remains authoritative for type checking. Its result
is folded back as per-candidate viability facts; the explicit tier is selected
only when at least one candidate that survived the functional-literal filter is
viable. The returned tier deliberately contains all those candidates, not just
the viable subset, preserving the original overload resolution behavior. -/
def finalCandidates (facts : Facts) : Option (List (CandidateFact × Nat)) :=
  match applicabilityCandidates facts with
  | none => none
  | some eligible =>
    if eligible.any fun entry => entry.1.probeViable then
      some eligible
    else
      none

def candidatesForPhase (facts : Facts) : SelectionPhase → Option (List (CandidateFact × Nat))
  | .structural => structuralCandidates facts
  | .applicability => applicabilityCandidates facts
  | .final => finalCandidates facts

theorem wildcard_import_never_contributes (path : List Nat) (aliasName : Option Nat) (calleeName : Nat) :
    contributesPath ⟨path, aliasName, true⟩ calleeName = false := by
  simp [contributesPath]

theorem aliased_explicit_import_matches_alias (path : List Nat) (name calleeName : Nat) :
    contributesPath ⟨path, some name, false⟩ calleeName = (name == calleeName) := rfl

theorem unaliased_explicit_import_matches_last_component (path : List Nat) (calleeName : Nat) :
    contributesPath ⟨path, none, false⟩ calleeName =
      (match path.getLast? with
      | some lastName => lastName == calleeName
      | none => false) := rfl

theorem mem_explicitImportPaths {imports : List ImportFact} {calleeName : Nat} {path : List Nat} :
    path ∈ explicitImportPaths imports calleeName ↔
      ∃ importFact, importFact ∈ imports ∧ importFact.path = path ∧
        contributesPath importFact calleeName = true := by
  simp [explicitImportPaths, List.mem_filterMap]
  constructor
  · rintro ⟨importFact, inImports, contributes, pathEq⟩
    exact ⟨importFact, inImports, pathEq, contributes⟩
  · rintro ⟨importFact, inImports, pathEq, contributes⟩
    exact ⟨importFact, inImports, contributes, pathEq⟩

theorem imported_entries_are_input_entries (facts : Facts) (importedPaths : List (List Nat))
    (entry : CandidateFact × Nat)
    (membership : entry ∈ importedCandidateEntries facts importedPaths) :
    entry ∈ facts.candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem same_package_entries_are_input_entries (facts : Facts) (entry : CandidateFact × Nat)
    (membership : entry ∈ samePackageCandidateEntries facts) :
    entry ∈ facts.candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem implicit_member_priority_disables_explicit_tier (facts : Facts) :
    structuralCandidates { facts with hasApplicableImplicitMembers := true } = none := by
  simp [structuralCandidates]

theorem missing_callee_disables_explicit_tier (facts : Facts) :
    structuralCandidates { facts with calleeName := none } = none := by
  simp [structuralCandidates]

theorem final_selection_requires_probe_viability_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := false
      imports := [⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[3, 2], true, false, false⟩,
        ⟨[1, 2], true, false, true⟩
      ]
    } = none := by
  native_decide

theorem explicit_import_wins_over_same_package_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := false
      imports := [⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[1, 2], true, false, false⟩,
        ⟨[3, 2], true, false, true⟩
      ]
    } = some [(⟨[3, 2], true, false, true⟩, 1)] := by
  native_decide

theorem mixed_candidate_disables_explicit_tier_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := false
      imports := [⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[3, 2], true, false, true⟩,
        ⟨[1, 2], true, false, true⟩,
        ⟨[9, 2], false, false, true⟩
      ]
    } = none := by
  native_decide

theorem duplicate_imports_preserve_candidate_order_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := false
      imports := [⟨[3, 2], none, false⟩, ⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[3, 2], true, false, true⟩,
        ⟨[1, 2], true, false, true⟩,
        ⟨[3, 2], true, false, false⟩
      ]
    } = some [
      (⟨[3, 2], true, false, true⟩, 0),
      (⟨[3, 2], true, false, false⟩, 2)
    ] := by
  native_decide

theorem functional_literal_filter_selects_only_fit_candidates_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := true
      imports := [⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[3, 2], true, false, true⟩,
        ⟨[1, 2], true, false, true⟩,
        ⟨[3, 2], true, true, true⟩
      ]
    } = some [(⟨[3, 2], true, true, true⟩, 2)] := by
  native_decide

theorem functional_literal_without_fit_disables_tier_instance :
    finalCandidates {
      packagePath := [1]
      calleeName := some 2
      hasApplicableImplicitMembers := false
      hasFunctionalLiteralArgs := true
      imports := [⟨[3, 2], none, false⟩]
      candidates := [
        ⟨[3, 2], true, false, true⟩,
        ⟨[1, 2], true, false, true⟩
      ]
    } = none := by
  native_decide

end ParserProofs.ExplicitImportTier
