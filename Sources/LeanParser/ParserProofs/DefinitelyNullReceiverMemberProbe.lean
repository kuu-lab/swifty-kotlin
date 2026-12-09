set_option warningAsError true

/-!
# Definitely-null receiver declared-member probe

This module owns the deterministic control-flow decisions of the Sema probe for
a receiver whose flow type collapsed to `Nothing?`. Swift remains responsible
for reading declarations and visibility, collecting candidates, and invoking
the overload resolver. The proofs here pin down when those expensive steps are
reached, how visible candidates outrank inaccessible private candidates, and
how the resolver result is mapped back to the probe outcome.
-/

namespace ParserProofs.DefinitelyNullReceiverMemberProbe

inductive NullnessGateAction where
  | none
  | queryDeclaredType
  deriving DecidableEq, Repr

inductive PreLookupAction where
  | none
  | lookupDeclaredMembers
  deriving DecidableEq, Repr

inductive CandidateAction where
  | none
  | resolveAccessible
  | inaccessiblePrivate
  deriving DecidableEq, Repr

inductive ResolverOutcome where
  | none
  | unsafeCall
  deriving DecidableEq, Repr

structure CandidateFact where
  hasSymbol : Bool
  accessible : Bool
  isPrivate : Bool
  deriving DecidableEq, Repr

structure CandidateSelection where
  action : CandidateAction
  inaccessiblePrivateIndex : Option Nat
  accessibleIndexes : List Nat
  deriving DecidableEq, Repr

/-- The first gate uses only facts already available before reading the
    receiver declaration. `queryDeclaredType` is permission to perform that
    declaration lookup, not permission to collect declared members yet. -/
def nullnessGate (safeCall lookupReceiverIsNullableNothing : Bool) : NullnessGateAction :=
  if safeCall then
    .none
  else if !lookupReceiverIsNullableNothing then
    .none
  else
    .queryDeclaredType

/-- The second gate runs after Swift has performed the declaration lookup
    permitted by `nullnessGate`. -/
def declaredTypeGate (hasDeclaredType : Bool) : PreLookupAction :=
  if hasDeclaredType then
    .lookupDeclaredMembers
  else
    .none

/-- The composed pre-lookup decision. Runtime calls the two gates separately
    so the declaration lookup remains lazy in exactly the same way as the
    original short-circuiting Swift guard. -/
def preLookupAction
    (safeCall lookupReceiverIsNullableNothing hasDeclaredType : Bool) : PreLookupAction :=
  match nullnessGate safeCall lookupReceiverIsNullableNothing with
  | .none => .none
  | .queryDeclaredType => declaredTypeGate hasDeclaredType

def isAccessibleCandidate (fact : CandidateFact) : Bool :=
  fact.hasSymbol && fact.accessible

def isInaccessiblePrivateCandidate (fact : CandidateFact) : Bool :=
  fact.hasSymbol && fact.isPrivate && !fact.accessible

/-- Indexes are produced from `List.range`, so the filter result retains the
    original candidate order. -/
def accessibleIndexes (facts : List CandidateFact) : List Nat :=
  (List.range facts.length).filter fun index =>
    match facts[index]? with
    | some fact => isAccessibleCandidate fact
    | none => false

/-- Indexes are produced from `List.range`, so the first result is the first
    inaccessible private candidate in declaration lookup order. -/
def inaccessiblePrivateIndexes (facts : List CandidateFact) : List Nat :=
  (List.range facts.length).filter fun index =>
    match facts[index]? with
    | some fact => isInaccessiblePrivateCandidate fact
    | none => false

def firstInaccessiblePrivateIndex (facts : List CandidateFact) : Option Nat :=
  (inaccessiblePrivateIndexes facts).head?

/-- Resolution is reachable only when at least one accessible candidate exists.
    Otherwise the first inaccessible private candidate is reported, and only
    the absence of both kinds leaves the ordinary fallback untouched. -/
def selectCandidateFacts (facts : List CandidateFact) : CandidateSelection :=
  let accessible := accessibleIndexes facts
  match accessible with
  | _ :: _ =>
      { action := .resolveAccessible
        inaccessiblePrivateIndex := none
        accessibleIndexes := accessible }
  | [] =>
      match firstInaccessiblePrivateIndex facts with
      | some index =>
          { action := .inaccessiblePrivate
            inaccessiblePrivateIndex := some index
            accessibleIndexes := [] }
      | none =>
          { action := .none
            inaccessiblePrivateIndex := none
            accessibleIndexes := [] }

/-- A chosen callee always proves member applicability. Without one, only the
    resolver's ambiguous-overload diagnostic still proves that a declared member
    shape was reached; every other failure is the ordinary fallback. -/
def resolverOutcome (chosenCallee ambiguousOverloadDiagnostic : Bool) : ResolverOutcome :=
  if chosenCallee then
    .unsafeCall
  else if ambiguousOverloadDiagnostic then
    .unsafeCall
  else
    .none

def nullnessGateActionToUInt64 : NullnessGateAction → UInt64
  | .none => 0
  | .queryDeclaredType => 1

def preLookupActionToUInt64 : PreLookupAction → UInt64
  | .none => 0
  | .lookupDeclaredMembers => 1

def candidateActionToUInt64 : CandidateAction → UInt64
  | .none => 0
  | .resolveAccessible => 1
  | .inaccessiblePrivate => 2

def resolverOutcomeToUInt64 : ResolverOutcome → UInt64
  | .none => 0
  | .unsafeCall => 1

theorem nullness_gate_exactly_when_receiver_facts_hold
    (safeCall lookupReceiverIsNullableNothing : Bool) :
    nullnessGate safeCall lookupReceiverIsNullableNothing = .queryDeclaredType ↔
      safeCall = false ∧ lookupReceiverIsNullableNothing = true := by
  cases safeCall <;> cases lookupReceiverIsNullableNothing <;> simp [nullnessGate]

theorem lookup_action_exactly_when_all_inputs_hold
    (safeCall lookupReceiverIsNullableNothing hasDeclaredType : Bool) :
    preLookupAction safeCall lookupReceiverIsNullableNothing hasDeclaredType =
        .lookupDeclaredMembers ↔
      safeCall = false ∧ lookupReceiverIsNullableNothing = true ∧ hasDeclaredType = true := by
  cases safeCall <;> cases lookupReceiverIsNullableNothing <;> cases hasDeclaredType <;>
    simp [preLookupAction, nullnessGate, declaredTypeGate]

theorem safe_call_never_reaches_lookup
    (lookupReceiverIsNullableNothing hasDeclaredType : Bool) :
    preLookupAction true lookupReceiverIsNullableNothing hasDeclaredType = .none := rfl

theorem non_nullable_nothing_never_reaches_lookup (hasDeclaredType : Bool) :
    preLookupAction false false hasDeclaredType = .none := rfl

theorem missing_declared_type_never_reaches_lookup :
    preLookupAction false true false = .none := rfl

theorem accessibleIndexes_in_range (facts : List CandidateFact) (index : Nat)
    (member : index ∈ accessibleIndexes facts) : index < facts.length := by
  exact List.mem_range.mp (List.mem_filter.mp member).1

theorem inaccessiblePrivateIndexes_in_range (facts : List CandidateFact) (index : Nat)
    (member : index ∈ inaccessiblePrivateIndexes facts) : index < facts.length := by
  exact List.mem_range.mp (List.mem_filter.mp member).1

theorem accessibleIndexes_are_in_lookup_order (facts : List CandidateFact) :
    (accessibleIndexes facts).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem inaccessiblePrivateIndexes_are_in_lookup_order (facts : List CandidateFact) :
    (inaccessiblePrivateIndexes facts).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem accessibleIndexes_are_accessible (facts : List CandidateFact) (index : Nat)
    (fact : CandidateFact)
    (member : index ∈ accessibleIndexes facts)
    (atElem : facts[index]? = some fact) :
    isAccessibleCandidate fact = true := by
  have predicate := (List.mem_filter.mp member).2
  simpa [accessibleIndexes, atElem] using predicate

theorem inaccessiblePrivateIndexes_are_private_and_inaccessible
    (facts : List CandidateFact) (index : Nat) (fact : CandidateFact)
    (member : index ∈ inaccessiblePrivateIndexes facts)
    (atElem : facts[index]? = some fact) :
    isInaccessiblePrivateCandidate fact = true := by
  have predicate := (List.mem_filter.mp member).2
  simpa [inaccessiblePrivateIndexes, atElem] using predicate

theorem accessible_candidates_select_resolution (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).action = .resolveAccessible := by
  unfold selectCandidateFacts
  cases head : accessibleIndexes facts with
  | nil => exact absurd head nonempty
  | cons first rest => rfl

theorem accessible_candidates_outrank_inaccessible_private (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).action ≠ .inaccessiblePrivate := by
  rw [accessible_candidates_select_resolution facts nonempty]
  intro impossible
  cases impossible

theorem resolution_uses_accessible_indexes_in_order (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).accessibleIndexes = accessibleIndexes facts := by
  unfold selectCandidateFacts
  cases head : accessibleIndexes facts with
  | nil => exact absurd head nonempty
  | cons first rest => rfl

theorem inaccessible_private_selected_when_no_accessible (facts : List CandidateFact)
    (index : Nat)
    (noAccessible : accessibleIndexes facts = [])
    (firstPrivate : firstInaccessiblePrivateIndex facts = some index) :
    selectCandidateFacts facts =
      { action := .inaccessiblePrivate
        inaccessiblePrivateIndex := some index
        accessibleIndexes := [] } := by
  simp [selectCandidateFacts, noAccessible, firstPrivate]

theorem no_candidates_or_only_non_private_inaccessible_selects_none
    (facts : List CandidateFact)
    (noAccessible : accessibleIndexes facts = [])
    (noPrivate : firstInaccessiblePrivateIndex facts = none) :
    selectCandidateFacts facts =
      { action := .none
        inaccessiblePrivateIndex := none
        accessibleIndexes := [] } := by
  simp [selectCandidateFacts, noAccessible, noPrivate]

theorem chosen_callee_is_unsafe_call (ambiguousOverloadDiagnostic : Bool) :
    resolverOutcome true ambiguousOverloadDiagnostic = .unsafeCall := rfl

theorem ambiguous_overload_diagnostic_is_unsafe_call :
    resolverOutcome false true = .unsafeCall := rfl

theorem other_resolver_failure_is_normal_fallback :
    resolverOutcome false false = .none := rfl

theorem resolver_outcome_exactly_unsafe_cases
    (chosenCallee ambiguousOverloadDiagnostic : Bool) :
    resolverOutcome chosenCallee ambiguousOverloadDiagnostic = .unsafeCall ↔
      chosenCallee = true ∨ ambiguousOverloadDiagnostic = true := by
  cases chosenCallee <;> cases ambiguousOverloadDiagnostic <;> simp [resolverOutcome]

end ParserProofs.DefinitelyNullReceiverMemberProbe
