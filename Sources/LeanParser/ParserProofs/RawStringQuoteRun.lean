namespace RawStringQuoteRun

/-- The half-open body and delimiter ranges are `[0, bodyEnd)` and `[bodyEnd, delimiterEnd)`.
An empty delimiter range means the run does not close the string. -/
structure Split where
  bodyEnd : Nat
  delimiterEnd : Nat

def split (length : Nat) : Split :=
  if length < 3 then ⟨length, length⟩ else ⟨length - 3, length⟩

theorem shortRun (length : Nat) (h : length < 3) : split length = ⟨length, length⟩ := by
  simp [split, h]

theorem exactlyThree : split 3 = ⟨0, 3⟩ := by
  rfl

theorem longRun (length : Nat) (h : 4 ≤ length) : split length = ⟨length - 3, length⟩ := by
  have h' : ¬ length < 3 := by omega
  simp [split, h']

theorem rangesPartitionRun (length : Nat) :
    (split length).bodyEnd ≤ (split length).delimiterEnd ∧ (split length).delimiterEnd = length := by
  unfold split
  split <;> simp

theorem rangesDoNotOverlap (length byte : Nat) :
    ¬ (byte < (split length).bodyEnd ∧
      (split length).bodyEnd ≤ byte ∧ byte < (split length).delimiterEnd) := by
  omega

theorem splitAtEOF (start length : Nat) :
    start + (split length).delimiterEnd = start + length ∧
      (start + (split length).bodyEnd = start + length ↔ length < 3) := by
  unfold split
  split <;> simp_all <;> omega

end RawStringQuoteRun
