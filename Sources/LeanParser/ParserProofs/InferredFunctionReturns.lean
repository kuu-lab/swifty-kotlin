set_option warningAsError true

/-!
Decision procedures for speculative inferred function-return checking.

The Swift driver owns the mutable symbol sets and diagnostic engine.  These
pure functions decide only which transition applies to one snapshot, so their
equivalence proofs can pin down the state contract without modelling the
resolver callback.
-/

namespace ParserProofs.InferredFunctionReturns

inductive StartAction where
  | skip
  | eager
  deriving Repr, DecidableEq

structure StartState where
  isRegistered : Bool
  isChecked : Bool
  isChecking : Bool
  isDeferred : Bool
  deriving Repr, DecidableEq

/-- Eager checking starts exactly for a registered function that is neither
complete nor already on the checking stack.  Deferral is deliberately not a
veto: entering the resolver clears that mark and gives the body another chance. -/
def chooseStart (state : StartState) : StartAction :=
  if state.isRegistered && !state.isChecked && !state.isChecking then
    .eager
  else
    .skip

theorem chooseStart_eq_eager_iff (state : StartState) :
    chooseStart state = .eager ↔
      state.isRegistered = true ∧ state.isChecked = false ∧ state.isChecking = false := by
  simp [chooseStart]

theorem chooseStart_ignores_deferred (state : StartState) (deferred : Bool) :
    chooseStart { state with isDeferred := deferred } = chooseStart state := by
  cases state
  cases deferred <;> simp [chooseStart]

inductive ProbeAction where
  | keep
  | rollback
  deriving Repr, DecidableEq

structure ProbeState where
  hasError : Bool
  hasRecursiveError : Bool
  deriving Repr, DecidableEq

/-- A speculative probe is rolled back only when it produced at least one
error and none of those errors is the recursive-inference diagnostic. -/
def chooseProbe (state : ProbeState) : ProbeAction :=
  if state.hasError && !state.hasRecursiveError then
    .rollback
  else
    .keep

theorem chooseProbe_eq_rollback_iff (state : ProbeState) :
    chooseProbe state = .rollback ↔ state.hasError = true ∧ state.hasRecursiveError = false := by
  simp [chooseProbe]

theorem chooseProbe_without_error_keeps (state : ProbeState)
    (noError : state.hasError = false) :
    chooseProbe state = .keep := by
  simp [chooseProbe, noError]

inductive RecursionAction where
  | inactive
  | deferOnly
  | deferAndDiagnose
  deriving Repr, DecidableEq

structure RecursionState where
  isRegistered : Bool
  isChecking : Bool
  hasDuplicateDiagnostic : Bool
  deriving Repr, DecidableEq

/-- Recursive-cycle handling is active only for a registered function already
on the checking stack.  Activation always defers the active inference sets;
the diagnostic itself is emitted only when the same range does not already carry it. -/
def chooseRecursion (state : RecursionState) : RecursionAction :=
  if state.isRegistered && state.isChecking then
    if state.hasDuplicateDiagnostic then
      .deferOnly
    else
      .deferAndDiagnose
  else
    .inactive

theorem chooseRecursion_eq_deferAndDiagnose_iff (state : RecursionState) :
    chooseRecursion state = .deferAndDiagnose ↔
      state.isRegistered = true ∧ state.isChecking = true ∧ state.hasDuplicateDiagnostic = false := by
  cases state with
  | mk registered checking duplicate =>
    cases registered <;> cases checking <;> cases duplicate <;> simp [chooseRecursion]

theorem chooseRecursion_eq_deferOnly_iff (state : RecursionState) :
    chooseRecursion state = .deferOnly ↔
      state.isRegistered = true ∧ state.isChecking = true ∧ state.hasDuplicateDiagnostic = true := by
  cases state with
  | mk registered checking duplicate =>
    cases registered <;> cases checking <;> cases duplicate <;> simp [chooseRecursion]

theorem chooseRecursion_inactive_unless_registered_and_checking (state : RecursionState)
    (blocked : state.isRegistered = false ∨ state.isChecking = false) :
    chooseRecursion state = .inactive := by
  rcases blocked with h | h <;> simp [chooseRecursion, h]

end ParserProofs.InferredFunctionReturns
