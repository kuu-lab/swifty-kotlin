set_option warningAsError true

namespace ParserProofs.CompoundContextualArgument

/-- The use-site projection shape of a type argument. `input` is Lean's spelling
    of Kotlin's `in` projection. -/
inductive ProjectionKind where
  | invariant
  | out
  | input
  | star
  deriving DecidableEq

/-- Oracle facts for one zipped pair of original and expected type arguments.
    `projectionsEqual` is exact `TypeArg` equality from Swift; the payload oracle
    is queried only for non-star original projections. -/
structure ProjectionFact where
  original : ProjectionKind
  expected : ProjectionKind
  payloadContainsNothing : Bool
  projectionsEqual : Bool
  deriving DecidableEq

/-- The compound-assignment projection compatibility rule. Star projections keep
    exact equality; every non-star payload may instead be accepted when it still
    contains `Nothing`, regardless of the expected projection's variance. -/
def projectionMatches (fact : ProjectionFact) : Bool :=
  match fact.original with
  | .star => fact.projectionsEqual
  | _ => fact.payloadContainsNothing || fact.projectionsEqual

/-- Swift-side availability facts for one operator candidate. The expected type
    is meaningful only when the relevant parameter or concrete-expected-type
    flag is set. -/
structure CandidateFact where
  hasUnarySignature : Bool
  hasParameterType : Bool
  typeVariableFree : Bool
  hasConcreteExpectedType : Bool
  hasClassTypePair : Bool
  expectedType : Nat
  projections : List ProjectionFact
  deriving DecidableEq

/-- A candidate contributes its parameter type directly when the original
    argument is the error type. Otherwise it must have a concrete expected type,
    a class-type pair, and compatible zipped projections. -/
def candidateExpectedType (originalIsError : Bool) (candidate : CandidateFact) : Option Nat :=
  if !candidate.hasUnarySignature || !candidate.hasParameterType || !candidate.typeVariableFree then
    none
  else if originalIsError then
    some candidate.expectedType
  else if candidate.hasConcreteExpectedType && candidate.hasClassTypePair &&
      candidate.projections.all projectionMatches then
    some candidate.expectedType
  else
    none

def insertExpectedType (type : Nat) (acc : List Nat) : List Nat :=
  if acc.any (· == type) then acc else type :: acc

/-- Set-like collection of candidate expected types. Duplicate type IDs collapse
    before the cardinality check. -/
def collectExpectedTypes (originalIsError : Bool) (candidates : List CandidateFact) : List Nat :=
  candidates.foldl (init := []) fun acc candidate =>
    match candidateExpectedType originalIsError candidate with
    | some type => insertExpectedType type acc
    | none => acc

/-- The contextual retry may steer inference only when the collected expected
    types converge to exactly one type ID. -/
def uniqueExpectedType (originalIsError : Bool) (candidates : List CandidateFact) : Option Nat :=
  match collectExpectedTypes originalIsError candidates with
  | [type] => some type
  | _ => none

/-- The side-condition that makes a nested call worth reconsidering before any
    operator candidate is inspected. -/
def contextualEligibility (isInferableNestedCall originalIsError originalContainsNothing : Bool) : Bool :=
  isInferableNestedCall && (originalIsError || originalContainsNothing)

/-- The full gate for performing nested-call re-inference. A clean original
    resolution suppresses the retry even when all other facts hold. -/
def shouldRetryNestedCall (eligible hasCandidates originalResolutionClean : Bool) : Bool :=
  eligible && hasCandidates && !originalResolutionClean

/-- Removed nested-argument diagnostics are restored only when the retry neither
    emitted a replacement error nor recovered a non-error type. -/
def shouldRestoreDiagnostics
    (retryEmittedError recoveredIsError recoveredContainsError hasRemovedDiagnostics : Bool) : Bool :=
  !retryEmittedError && (recoveredIsError || recoveredContainsError) && hasRemovedDiagnostics

/-- A valid concrete candidate without projection arguments, used by convergence
    theorems below. -/
def concreteCandidate (type : Nat) : CandidateFact :=
  ⟨true, true, true, true, true, type, []⟩

theorem nothing_payload_overrides_non_star_projection_shape (original expected : ProjectionKind) :
    original ≠ .star →
    projectionMatches ⟨original, expected, true, false⟩ = true := by
  cases original <;> intro h <;> first | contradiction | rfl

theorem exact_projection_matches_without_nothing (original expected : ProjectionKind) :
    projectionMatches ⟨original, expected, false, true⟩ = true := by
  cases original <;> rfl

theorem star_requires_exact_projection (expected : ProjectionKind) :
    projectionMatches ⟨.star, expected, true, false⟩ = false := rfl

theorem non_star_requires_nothing_or_equality (original expected : ProjectionKind) :
    original ≠ .star →
    projectionMatches ⟨original, expected, false, false⟩ = false := by
  cases original <;> intro h <;> first | contradiction | rfl

theorem error_original_uses_parameter_without_projection_check (type : Nat) :
    candidateExpectedType true ⟨true, true, true, false, false, type, []⟩ = some type := rfl

theorem duplicate_expected_types_converge_instance :
    uniqueExpectedType false [concreteCandidate 7, concreteCandidate 7] = some 7 := by
  native_decide

theorem conflicting_expected_types_do_not_converge_instance :
    uniqueExpectedType false [concreteCandidate 7, concreteCandidate 11] = none := by
  native_decide

theorem missing_unary_signature_contributes_no_expected_type (candidate : CandidateFact) :
    candidate.hasUnarySignature = false →
    candidateExpectedType false candidate = none := by
  intro h
  simp [candidateExpectedType, h]

theorem clean_original_resolution_suppresses_retry (eligible hasCandidates : Bool) :
    shouldRetryNestedCall eligible hasCandidates true = false := by
  cases eligible <;> cases hasCandidates <;> rfl

theorem non_inferable_value_is_not_eligible (originalIsError originalContainsNothing : Bool) :
    contextualEligibility false originalIsError originalContainsNothing = false := rfl

theorem retry_emitted_error_suppresses_restore
    (recoveredIsError recoveredContainsError hasRemovedDiagnostics : Bool) :
    shouldRestoreDiagnostics true recoveredIsError recoveredContainsError hasRemovedDiagnostics = false := rfl

theorem failed_quiet_retry_restores_removed_diagnostics :
    shouldRestoreDiagnostics false true false true = true ∧
    shouldRestoreDiagnostics false false true true = true := ⟨rfl, rfl⟩

theorem successful_or_clean_retry_does_not_restore :
    shouldRestoreDiagnostics false false false true = false ∧
    shouldRestoreDiagnostics false true false false = false := ⟨rfl, rfl⟩

end ParserProofs.CompoundContextualArgument
