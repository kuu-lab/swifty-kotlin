import Std.Data.HashSet

namespace ParserProofs.ListViewCheckContinuation

inductive Instruction where
  | constant
  | copy (source destination : UInt32)
  | jumpIfNotNull (operand : UInt32)
  | other

private def scan (read : Nat → Instruction) (slots : Std.HashSet UInt32) (offset : Nat) :
    Nat → Nat
  | 0 => 0
  | remaining + 1 =>
    match read offset with
    | .constant => scan read slots (offset + 1) remaining
    | .copy source destination =>
      let slots := if slots.contains source then slots.insert destination else slots
      scan read slots (offset + 1) remaining
    | .jumpIfNotNull operand => if slots.contains operand then offset + 1 else 0
    | .other => 0

def prefixLength (read : Nat → Instruction) (count : Nat) (thrown : UInt32) : Nat :=
  scan read ((∅ : Std.HashSet UInt32).insert thrown) 0 count

private theorem scan_selects_jump (read : Nat → Instruction) (slots : Std.HashSet UInt32)
    (offset remaining : Nat) (selected : scan read slots offset remaining ≠ 0) :
    scan read slots offset remaining ≤ offset + remaining ∧
      ∃ operand, read (scan read slots offset remaining - 1) = .jumpIfNotNull operand := by
  induction remaining generalizing slots offset with
  | zero => simp [scan] at selected
  | succ remaining ih =>
    cases instruction : read offset with
    | constant =>
      simp only [scan, instruction] at selected ⊢
      have result := ih slots (offset + 1) selected
      exact ⟨by omega, result.2⟩
    | copy source destination =>
      simp only [scan, instruction] at selected ⊢
      have result := ih _ (offset + 1) selected
      exact ⟨by omega, result.2⟩
    | jumpIfNotNull operand =>
      simp only [scan, instruction] at selected ⊢
      cases tracked : slots.contains operand
      · simp [tracked] at selected
      · simp [tracked, instruction] <;> omega
    | other => simp [scan, instruction] at selected

theorem prefix_selects_jump (read : Nat → Instruction) (count : Nat) (thrown : UInt32)
    (selected : prefixLength read count thrown ≠ 0) :
    prefixLength read count thrown ≤ count ∧
      ∃ operand, read (prefixLength read count thrown - 1) = .jumpIfNotNull operand := by
  simpa [prefixLength] using scan_selects_jump read _ 0 count selected

end ParserProofs.ListViewCheckContinuation
