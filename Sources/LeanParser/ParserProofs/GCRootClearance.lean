set_option warningAsError true

namespace ParserProofs.GCRootClearance

def slotFor (slots : List (Nat × Nat)) (expression : Nat) : Option Nat :=
  (slots.find? (fun entry => entry.1 = expression)).map Prod.snd

def isClearable (live : List Nat) (slots : List (Nat × Nat)) (rootCount expression : Nat) : Bool :=
  !live.contains expression &&
    match slotFor slots expression with
    | some slot => slot < rootCount
    | none => false

def clearancePlan (candidates live : List Nat) (slots : List (Nat × Nat)) (rootCount : Nat) : List Nat :=
  candidates.filter (fun expression => isClearable live slots rootCount expression)

theorem clearancePlan_subset_candidates (candidates live : List Nat) (slots : List (Nat × Nat))
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    expression ∈ candidates := by
  exact (List.mem_filter.mp member).1

theorem clearancePlan_not_live (candidates live : List Nat) (slots : List (Nat × Nat))
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    expression ∉ live := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  exact clearable.1

theorem clearancePlan_slot_in_bounds (candidates live : List Nat) (slots : List (Nat × Nat))
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    ∃ slot, slotFor slots expression = some slot ∧ slot < rootCount := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  cases slotResult : slotFor slots expression with
  | none =>
      simp [slotResult] at clearable
  | some slot =>
      simp [slotResult] at clearable
      exact ⟨slot, rfl, clearable.2⟩

end ParserProofs.GCRootClearance
