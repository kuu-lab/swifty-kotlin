set_option warningAsError true

/-!
# Static-method tier selection for class-name receivers

This module models the deterministic part of the class-name receiver path in
`CallTypeChecker+MemberCallInferenceRegularClassNameReceiver.swift`. Swift still
owns symbol-table lookups, lazy imported-metadata materialization, visibility
checking, overload resolution, and diagnostic emission. Lean owns the candidate
predicate, the fully-qualified-to-short-name tier fallback, and the ordering
rule that gives an inaccessible candidate the visibility diagnostic before any
visible overload is resolved.

Symbols and symbol kinds travel as numeric transport facts. Equality of the
owner edge is the only operation performed on symbol words, so the model does
not need source spellings or the compiler's concrete integer representation.
-/

namespace ParserProofs.StaticMethodTier

inductive LookupTier where
  | qualified
  | shortName
  deriving DecidableEq, Repr

/-- Facts needed by the static-member predicate. `parent` is optional because
metadata may not provide an owner edge. `hasSignature` and
`receiverTypeAbsent` are separate facts so the model exactly represents the
production guard rather than inferring one fact from the other. -/
structure CandidateFacts where
  symbolPresent : Bool
  isFunction : Bool
  parent : Option Nat
  hasSignature : Bool
  receiverTypeAbsent : Bool
  deriving DecidableEq, Repr

inductive CandidatePlan where
  | candidates (indices : List Nat)
  | shortNameFallback
  | noCandidates
  deriving DecidableEq, Repr

inductive VisibilityOutcome where
  | elided
  | visible
  | invisible
  deriving DecidableEq, Repr

inductive VisibilityPlan where
  | fallthrough
  | diagnoseInvisible (index : Nat)
  | resolveVisible (indices : List Nat)
  deriving DecidableEq, Repr

/-- A static-method candidate is a present function symbol owned directly by
the receiver nominal, with a known signature and no receiver parameter. The
owner comparison is strict equality: inherited members and same-named members
of other classifiers are outside this pseudo-static tier. -/
def eligibleCandidate (owner : Nat) (candidate : CandidateFacts) : Bool :=
  candidate.symbolPresent &&
    candidate.isFunction &&
    candidate.parent == some owner &&
    candidate.hasSignature &&
    candidate.receiverTypeAbsent

def eligibleCandidateEntries (owner : Nat) (candidates : List CandidateFacts) :
    List (CandidateFacts × Nat) :=
  candidates.zipIdx.filter fun entry => eligibleCandidate owner entry.1

/-- Fully-qualified lookup is authoritative when it yields at least one
eligible static method. Only an empty filtered tier may perform the legacy
short-name lookup; after that lookup there is no further static-method tier. -/
def candidatePlan (tier : LookupTier) (owner : Nat) (candidates : List CandidateFacts) :
    CandidatePlan :=
  let eligible := eligibleCandidateEntries owner candidates
  if eligible.isEmpty then
    match tier with
    | .qualified => .shortNameFallback
    | .shortName => .noCandidates
  else
    .candidates (eligible.map fun entry => entry.2)

def firstInvisibleEntry (outcomes : List VisibilityOutcome) : Option (VisibilityOutcome × Nat) :=
  outcomes.zipIdx.find? fun entry => entry.1 == .invisible

def visibleEntries (outcomes : List VisibilityOutcome) : List (VisibilityOutcome × Nat) :=
  outcomes.zipIdx.filter fun entry => entry.1 == .visible

/-- Inaccessible candidates are diagnosed before overload resolution, even if
the same tier also contains visible candidates. Hidden-compatibility symbols
that the host visibility partition elided entirely do not produce either arm;
when nothing visible remains, the caller falls through to the next receiver
interpretation. -/
def visibilityPlan (outcomes : List VisibilityOutcome) : VisibilityPlan :=
  match firstInvisibleEntry outcomes with
  | some entry => .diagnoseInvisible entry.2
  | none =>
    let visible := visibleEntries outcomes
    if visible.isEmpty then
      .fallthrough
    else
      .resolveVisible (visible.map fun entry => entry.2)

theorem eligible_entries_are_input_entries (owner : Nat) (candidates : List CandidateFacts)
    (entry : CandidateFacts × Nat)
    (membership : entry ∈ eligibleCandidateEntries owner candidates) :
    entry ∈ candidates.zipIdx := by
  exact (List.mem_filter.mp membership).1

theorem qualified_empty_requests_short_lookup (owner : Nat) (candidates : List CandidateFacts)
    (empty : eligibleCandidateEntries owner candidates = []) :
    candidatePlan .qualified owner candidates = .shortNameFallback := by
  simp [candidatePlan, empty]

theorem short_name_empty_has_no_candidates (owner : Nat) (candidates : List CandidateFacts)
    (empty : eligibleCandidateEntries owner candidates = []) :
    candidatePlan .shortName owner candidates = .noCandidates := by
  simp [candidatePlan, empty]

theorem existing_first_invisible_is_diagnostic (outcomes : List VisibilityOutcome)
    (entry : VisibilityOutcome × Nat)
    (first : firstInvisibleEntry outcomes = some entry) :
    visibilityPlan outcomes = .diagnoseInvisible entry.2 := by
  simp [visibilityPlan, first]

theorem static_predicate_requires_owner_signature_and_no_receiver
    (owner : Nat) (candidate : CandidateFacts) :
    eligibleCandidate owner candidate = true ↔
      candidate.symbolPresent = true ∧
      candidate.isFunction = true ∧
      candidate.parent = some owner ∧
      candidate.hasSignature = true ∧
      candidate.receiverTypeAbsent = true := by
  simp [eligibleCandidate, Bool.and_eq_true, beq_iff_eq, and_assoc]

theorem qualified_hit_never_falls_back
    (owner : Nat) (candidates : List CandidateFacts)
    (hNonEmpty : eligibleCandidateEntries owner candidates ≠ []) :
    candidatePlan .qualified owner candidates =
      .candidates ((eligibleCandidateEntries owner candidates).map fun entry => entry.2) := by
  unfold candidatePlan
  cases hElig : eligibleCandidateEntries owner candidates with
  | nil => exact absurd hElig hNonEmpty
  | cons head tail => simp

theorem qualified_empty_falls_back (owner : Nat) :
    candidatePlan .qualified owner [] = .shortNameFallback := by
  simp [candidatePlan, eligibleCandidateEntries]

theorem short_name_empty_is_terminal (owner : Nat) :
    candidatePlan .shortName owner [] = .noCandidates := by
  simp [candidatePlan, eligibleCandidateEntries]

private theorem find?_zipIdx_of_mem {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hMem : ∃ x ∈ xs, p x = true) :
    ∃ entry, (xs.zipIdx start).find? (fun e => p e.1) = some entry := by
  induction xs generalizing start with
  | nil =>
    rcases hMem with ⟨_, hIn, _⟩
    simp at hIn
  | cons x rest ih =>
    simp only [List.zipIdx_cons, List.find?_cons]
    cases hp : p x with
    | true => exact ⟨(x, start), rfl⟩
    | false =>
      have hRest : ∃ y ∈ rest, p y = true := by
        rcases hMem with ⟨y, hIn, hy⟩
        simp only [List.mem_cons] at hIn
        rcases hIn with rfl | hInRest
        · rw [hp] at hy; contradiction
        · exact ⟨y, hInRest, hy⟩
      exact ih (start + 1) hRest

theorem invisible_wins_over_visible (outcomes : List VisibilityOutcome)
    (hInv : .invisible ∈ outcomes) :
    ∃ index, visibilityPlan outcomes = .diagnoseInvisible index := by
  have hFind := find?_zipIdx_of_mem outcomes (fun o => o == .invisible) 0
    ⟨.invisible, hInv, by simp⟩
  rcases hFind with ⟨entry, hEntry⟩
  exact ⟨entry.2, existing_first_invisible_is_diagnostic outcomes entry hEntry⟩

private theorem find?_zipIdx_none_of_all_false {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hAll : ∀ x ∈ xs, p x = false) :
    (xs.zipIdx start).find? (fun e => p e.1) = none := by
  induction xs generalizing start with
  | nil => rfl
  | cons x rest ih =>
    have hx : p x = false := hAll x (by simp)
    have hRest : ∀ y ∈ rest, p y = false := fun y hy => hAll y (by simp [hy])
    simp [List.zipIdx_cons, hx, ih (start + 1) hRest]

private theorem filter_zipIdx_empty_of_all_false {α : Type} (xs : List α) (p : α → Bool) (start : Nat)
    (hAll : ∀ x ∈ xs, p x = false) :
    (xs.zipIdx start).filter (fun e => p e.1) = [] := by
  induction xs generalizing start with
  | nil => rfl
  | cons x rest ih =>
    have hx : p x = false := hAll x (by simp)
    have hRest : ∀ y ∈ rest, p y = false := fun y hy => hAll y (by simp [hy])
    simp [List.zipIdx_cons, hx, ih (start + 1) hRest]

theorem visible_indices_preserve_candidate_order (outcomes : List VisibilityOutcome)
    (hNoInv : ∀ o ∈ outcomes, o ≠ .invisible)
    (hNonEmpty : visibleEntries outcomes ≠ []) :
    visibilityPlan outcomes = .resolveVisible ((visibleEntries outcomes).map fun entry => entry.2) := by
  have hNone : firstInvisibleEntry outcomes = none := by
    unfold firstInvisibleEntry
    exact find?_zipIdx_none_of_all_false outcomes (fun o => o == .invisible) 0 (by
      intro o ho
      simp [hNoInv o ho])
  unfold visibilityPlan
  rw [hNone]
  cases hVis : visibleEntries outcomes with
  | nil => exact absurd hVis hNonEmpty
  | cons head tail => simp

theorem elided_only_tier_falls_through (outcomes : List VisibilityOutcome)
    (hElided : ∀ o ∈ outcomes, o = .elided) :
    visibilityPlan outcomes = .fallthrough := by
  have hNone : firstInvisibleEntry outcomes = none := by
    unfold firstInvisibleEntry
    exact find?_zipIdx_none_of_all_false outcomes (fun o => o == .invisible) 0 (by
      intro o ho
      rw [hElided o ho]
      rfl)
  have hEmpty : visibleEntries outcomes = [] := by
    unfold visibleEntries
    exact filter_zipIdx_empty_of_all_false outcomes (fun o => o == .visible) 0 (by
      intro o ho
      rw [hElided o ho]
      rfl)
  simp [visibilityPlan, hNone, hEmpty]

end ParserProofs.StaticMethodTier
