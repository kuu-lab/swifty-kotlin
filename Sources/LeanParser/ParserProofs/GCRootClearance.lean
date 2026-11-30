set_option warningAsError true

namespace ParserProofs.GCRootClearance

def liveAt (live : Array Bool) (expression : Nat) : Bool :=
  live.getD expression false

def slotAt (slots : Array Nat) (rootCount expression : Nat) : Nat :=
  slots.getD expression rootCount

def isClearable (live : Array Bool) (slots : Array Nat) (rootCount expression : Nat) : Bool :=
  !liveAt live expression && slotAt slots rootCount expression < rootCount

def clearancePlan (candidates : List Nat) (live : Array Bool) (slots : Array Nat) (rootCount : Nat) : List Nat :=
  candidates.filter (fun expression => isClearable live slots rootCount expression)

theorem clearancePlan_subset_candidates (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    expression ∈ candidates := by
  exact (List.mem_filter.mp member).1

theorem clearancePlan_not_live (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    liveAt live expression = false := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  exact clearable.1

theorem clearancePlan_slot_in_bounds (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    slotAt slots rootCount expression < rootCount := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  exact clearable.2

end ParserProofs.GCRootClearance
