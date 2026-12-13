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

theorem static_predicate_requires_owner_signature_and_no_receiver_instance :
    let owner := 42
    let valid := CandidateFacts.mk true true (some owner) true true
    let wrongOwner := CandidateFacts.mk true true (some 7) true true
    let missingSignature := CandidateFacts.mk true true (some owner) false true
    let extensionReceiver := CandidateFacts.mk true true (some owner) true false
    let property := CandidateFacts.mk true false (some owner) true true
    candidatePlan .qualified owner [wrongOwner, missingSignature, extensionReceiver, property, valid] =
      .candidates [4] := by
  native_decide

theorem qualified_hit_never_falls_back_instance :
    let owner := 42
    let valid := CandidateFacts.mk true true (some owner) true true
    candidatePlan .qualified owner [valid] = .candidates [0] := by
  native_decide

theorem qualified_empty_falls_back_instance :
    candidatePlan .qualified 42 [] = .shortNameFallback := by
  native_decide

theorem short_name_empty_is_terminal_instance :
    candidatePlan .shortName 42 [] = .noCandidates := by
  native_decide

theorem invisible_wins_over_visible_instance :
    visibilityPlan [.visible, .invisible, .visible] = .diagnoseInvisible 1 := by
  native_decide

theorem visible_indices_preserve_candidate_order_instance :
    visibilityPlan [.visible, .elided, .visible] = .resolveVisible [0, 2] := by
  native_decide

theorem elided_only_tier_falls_through_instance :
    visibilityPlan [.elided, .elided] = .fallthrough := by
  native_decide

end ParserProofs.StaticMethodTier
