set_option warningAsError true

namespace ParserProofs.BlockNormalization

inductive InstructionKind where
  | beginBlock | endBlock | returnUnit | returnValue | other
deriving DecidableEq, Repr

def isBlock : InstructionKind → Bool
  | .beginBlock | .endBlock => true
  | _ => false

def isReturn : InstructionKind → Bool
  | .returnUnit | .returnValue => true
  | _ => false

def terminates (xs : List InstructionKind) : Bool :=
  match xs.getLast? with
  | some instruction => isReturn instruction
  | none => false

def kept (xs : List InstructionKind) : List InstructionKind :=
  xs.filter (fun instruction => !isBlock instruction)

def normalize (xs : List InstructionKind) : List InstructionKind :=
  let result := kept xs
  if terminates result then result else result ++ [.returnUnit]

theorem kept_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ kept xs, isBlock instruction = false := by
  intro instruction member
  have h := List.mem_filter.mp member
  simpa [Bool.not_eq_true'] using h.2


theorem kept_preserves_instruction_order (xs : List InstructionKind) :
    List.Sublist (kept xs) xs := by
  exact List.filter_sublist

theorem normalize_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ normalize xs, isBlock instruction = false := by
  intro instruction member
  unfold normalize at member
  by_cases terminal : terminates (kept xs)
  · simp [terminal] at member
    exact kept_no_blocks xs instruction member
  · simp [terminal] at member
    cases member with
    | inl keptMember => exact kept_no_blocks xs instruction keptMember
    | inr appended =>
      simp at appended
      simp [appended, isBlock]

theorem normalize_terminates (xs : List InstructionKind) :
    terminates (normalize xs) = true := by
  unfold normalize
  by_cases terminal : terminates (kept xs) = true
  · rw [if_pos terminal]
    exact terminal
  · rw [if_neg terminal]
    unfold terminates
    rw [List.getLast?_append]
    simp [isReturn]

theorem kept_normalize (xs : List InstructionKind) :
    kept (normalize xs) = normalize xs := by
  apply List.filter_eq_self.mpr
  intro instruction member
  have noBlock := normalize_no_blocks xs instruction member
  simp [noBlock]

theorem normalize_idempotent (xs : List InstructionKind) :
    normalize (normalize xs) = normalize xs := by
  show (let result := kept (normalize xs)
        if terminates result then result else result ++ [.returnUnit]) = normalize xs
  rw [kept_normalize]
  have terminal := normalize_terminates xs
  simp [terminal]

end ParserProofs.BlockNormalization
