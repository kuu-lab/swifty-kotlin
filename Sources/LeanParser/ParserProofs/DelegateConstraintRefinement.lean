set_option warningAsError true

namespace ParserProofs.DelegateConstraintRefinement

structure Edge where
  subtype : Nat
  supertype : Nat

inductive Bound where
  | lower
  | upper
  deriving DecidableEq

def boundFor (subtypeSolved supertypeSolved : Bool) : Option Bound :=
  match subtypeSolved, supertypeSolved with
  | true, false => some .lower
  | false, true => some .upper
  | _, _ => none

def next (solved : Array Bool) (edges : Array Edge) (round : Nat) : Array (Nat × Bound) :=
  if round >= max 1 solved.size then #[] else Id.run do
    let mut actions := #[]
    let mut index := 0
    for edge in edges do
      if let some bound := boundFor (solved[edge.subtype]?.getD false)
          (solved[edge.supertype]?.getD false) then
        actions := actions.push (index, bound)
      index := index + 1
    return actions

theorem lower_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .lower ↔
      subtypeSolved = true ∧ supertypeSolved = false := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem upper_bound_iff (subtypeSolved supertypeSolved : Bool) :
    boundFor subtypeSolved supertypeSolved = some .upper ↔
      subtypeSolved = false ∧ supertypeSolved = true := by
  cases subtypeSolved <;> cases supertypeSolved <;> decide

theorem stops_at_round_limit (solved : Array Bool) (edges : Array Edge) (round : Nat)
    (exhausted : round ≥ max 1 solved.size) : next solved edges round = #[] := by
  simp [next, exhausted]

theorem preserves_edge_order_and_multiplicity :
    next #[true, false, true] #[⟨1, 2⟩, ⟨0, 1⟩, ⟨0, 2⟩, ⟨0, 1⟩] 0 =
      #[(0, .upper), (1, .lower), (3, .lower)] := by decide +kernel

theorem unbound_cycle_has_no_action :
    next #[false, false] #[⟨0, 1⟩, ⟨1, 0⟩] 0 = #[] := by decide +kernel

end ParserProofs.DelegateConstraintRefinement
