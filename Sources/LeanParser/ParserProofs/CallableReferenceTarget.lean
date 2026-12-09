import Std

namespace ParserProofs.CallableReferenceTarget

inductive ExpectedContext where
  | unconstrained
  | returnOnly
  | function (allowRelaxedReturn : Bool)
  | invalid

inductive Probe where
  | returnOnly
  | exactFunction
  | relaxedReturn
  deriving DecidableEq

structure Binding where
  requiresAdapter : Bool
  isGeneric : Bool

def Binding.priority (binding : Binding) : Nat :=
  (if binding.requiresAdapter then 2 else 0) + (if binding.isGeneric then 1 else 0)

private def onlyCandidate : List Nat → Option Nat
  | [candidate] => some candidate
  | _ => none

private def strongestMatch [Monad m] (candidates : List Nat) (probe : Probe)
    (bindingFor : Probe → Nat → m (Option Binding)) : m (Option Nat) := do
  let mut best : Option (Nat × Nat) := none
  for candidate in candidates do
    if let some binding ← bindingFor probe candidate then
      -- A relaxed match had no exact binding, so the exact adapter check did not rank it as an adapter.
      let priority := if probe == .relaxedReturn then { binding with requiresAdapter := false }.priority
        else binding.priority
      if best.all (fun (_, bestPriority) => priority < bestPriority) then
        best := some (candidate, priority)
  return best.map Prod.fst

def choose [Monad m] (candidates : List Nat) (expectedContext : m ExpectedContext)
    (bindingFor : Probe → Nat → m (Option Binding))
    (allowsUnmatched : Nat → m Bool) : m (Option Nat) := do
  if candidates.isEmpty then return none
  let sorted := candidates.mergeSort (· ≤ ·)
  let singleton := onlyCandidate sorted
  match ← expectedContext with
  | .unconstrained => return singleton
  | .invalid => return none
  | .returnOnly =>
    let matched ← sorted.filterM fun candidate => return (← bindingFor .returnOnly candidate).isSome
    return if matched.isEmpty then singleton else onlyCandidate matched
  | .function allowRelaxedReturn =>
    let exact ← strongestMatch sorted .exactFunction bindingFor
    if exact.isSome then return exact
    if allowRelaxedReturn then
      let relaxed ← strongestMatch sorted .relaxedReturn bindingFor
      if relaxed.isSome then return relaxed
    let some candidate := singleton | return none
    return if ← allowsUnmatched candidate then singleton else none

theorem direct_before_adapter (directGeneric adapterGeneric : Bool) :
    (Binding.mk false directGeneric).priority < (Binding.mk true adapterGeneric).priority := by
  cases directGeneric <;> cases adapterGeneric <;> decide

theorem concrete_before_generic (requiresAdapter : Bool) :
    (Binding.mk requiresAdapter false).priority < (Binding.mk requiresAdapter true).priority := by
  cases requiresAdapter <;> decide

theorem onlyCandidate_eq_some (candidates : List Nat) (candidate : Nat) :
    onlyCandidate candidates = some candidate ↔ candidates = [candidate] := by
  cases candidates with
  | nil => simp [onlyCandidate]
  | cons first rest =>
    cases rest with
    | nil => simp [onlyCandidate]
    | cons second tail => simp [onlyCandidate]

end ParserProofs.CallableReferenceTarget
