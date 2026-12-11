import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.EffectiveSAM

structure Requirement where
  key : Nat
  isProperty : Bool

inductive Disposition where
  | skip
  | reject
  | function (key : Nat)

def disposition (covered : Std.HashSet Nat) (member : Requirement) : Disposition :=
  if member.key != 0 && covered.contains member.key then .skip
  else if member.isProperty then .reject
  else if member.key == 0 then .skip
  else .function member.key

def preferNewOwner [Monad m] (owner : Nat → m (Option Nat)) (isSubtype : Nat → Nat → m Bool)
    (candidate existing : Nat) : m Bool := do
  let some oldOwner ← owner existing | return true
  let some newOwner ← owner candidate | return true
  isSubtype newOwner oldOwner

def select [Monad m] (covered : Std.HashSet Nat) (count : Nat)
    (requirement : Nat → m Requirement) (owner : Nat → m (Option Nat))
    (isSubtype : Nat → Nat → m Bool) : m (Option Nat) := do
  let mut requirements : Std.HashMap Nat Nat := {}
  for candidate in [:count] do
    match disposition covered (← requirement candidate) with
    | .skip => pure ()
    | .reject => return none
    | .function key =>
      if let some existing := requirements[key]? then
        unless ← preferNewOwner owner isSubtype candidate existing do continue
      requirements := requirements.insert key candidate
  if requirements.size == 1 then
    return requirements.toList.head?.map Prod.snd
  return none

theorem covered_requirement_skipped (covered : Std.HashSet Nat) (key : Nat) (isProperty : Bool)
    (valid : key != 0) (present : covered.contains key) :
    disposition covered ⟨key, isProperty⟩ = .skip := by
  simp [disposition, show (key != 0) = true from valid, show covered.contains key = true from present]

theorem uncovered_property_rejects (covered : Std.HashSet Nat) (key : Nat)
    (uncovered : (key != 0 && covered.contains key) = false) :
    disposition covered ⟨key, true⟩ = .reject := by
  simp [disposition, uncovered]

theorem owners_use_nominal_subtyping (owner : Nat → Option Nat) (isSubtype : Nat → Nat → Bool)
    (candidate existing newOwner oldOwner : Nat)
    (newPresent : owner candidate = some newOwner) (oldPresent : owner existing = some oldOwner) :
    Id.run (preferNewOwner (fun i => pure (owner i)) (fun a b => pure (isSubtype a b))
      candidate existing) = isSubtype newOwner oldOwner := by
  simp [preferNewOwner, newPresent, oldPresent, Id.run, bind, pure]

end ParserProofs.EffectiveSAM
