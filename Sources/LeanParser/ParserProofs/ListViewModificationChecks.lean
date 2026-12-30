import Std.Data.HashSet.Basic

/-! Pure decisions for placing list-view modification checks and matching their exceptional continuation. -/

namespace ParserProofs.ListViewCheckTargets

private def owners : List String :=
  ["List", "MutableList", "Collection", "MutableCollection",
   "Iterable", "MutableIterable", "AbstractList", "AbstractMutableList"]

private def selfCheckingMembers : List String :=
  ["get", "set", "add", "removeAt", "subList"]

def memberNeedsCheck (owner member : String) : Bool :=
  owners.contains owner &&
    !((owner == "List" || owner == "MutableList") && selfCheckingMembers.contains member)

def bridgeChecksItself (bridge : String) : Bool :=
  ["__kk_list_check_modification", "__kk_list_get", "__kk_list_size_checked", "kk_list_iterator_at", "kk_list_subList",
   "__kk_list_as_reversed", "__kk_mutable_list_as_reversed",
   "__kk_mutable_list_set", "__kk_mutable_list_add", "__kk_mutable_list_add_at",
   "__kk_mutable_list_addAll_at", "__kk_mutable_list_removeAt"].contains bridge

def argumentNeedsCheck (parameter : String) : Bool :=
  ["listRaw", "collRaw", "collectionRaw", "iterableRaw"].contains parameter

theorem selfCheckingMemberIsSkipped {owner member : String}
    (hOwner : owner = "List" ∨ owner = "MutableList")
    (hMember : selfCheckingMembers.contains member = true) :
    memberNeedsCheck owner member = false := by
  rcases hOwner with rfl | rfl <;> rw [memberNeedsCheck, hMember] <;> simp

theorem otherOwnersKeepTheirMemberChecks {owner member : String}
    (hList : owner ≠ "List") (hMutableList : owner ≠ "MutableList") :
    memberNeedsCheck owner member = owners.contains owner := by
  simp [memberNeedsCheck, hList, hMutableList]

end ParserProofs.ListViewCheckTargets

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
      · simp [instruction] <;> omega
    | other => simp [scan, instruction] at selected

theorem prefix_selects_jump (read : Nat → Instruction) (count : Nat) (thrown : UInt32)
    (selected : prefixLength read count thrown ≠ 0) :
    prefixLength read count thrown ≤ count ∧
      ∃ operand, read (prefixLength read count thrown - 1) = .jumpIfNotNull operand := by
  simpa [prefixLength] using scan_selects_jump read _ 0 count selected

end ParserProofs.ListViewCheckContinuation
