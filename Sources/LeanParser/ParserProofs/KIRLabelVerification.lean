import Std.Data.HashSet.Basic

set_option warningAsError true

namespace ParserProofs.KIRLabelVerification

inductive Kind where
  | label
  | jump
  | conditionalJump
  deriving DecidableEq

structure Instruction where
  id : Nat
  kind : Kind
  target : Int32

private abbrev Labels := Std.HashSet Int32

private def remember (seen : Labels) (instruction : Instruction) : Labels :=
  match instruction.kind with
  | .label => seen.insert instruction.target
  | _ => seen

private def rejects (defined seen : Labels) (inlineOnly : Bool) (instruction : Instruction) : Bool :=
  let target := instruction.target
  match instruction.kind with
  | .label => seen.contains target
  | .jump =>
    -- A marker encodes the negation of a positive Int32 label.
    let externalMarker := target < 0 && target != Int32.minValue
    !(inlineOnly && externalMarker) && !defined.contains target
  | .conditionalJump => !defined.contains target

private def scan (defined : Labels) (inlineOnly : Bool) :
    List Instruction → Labels → Nat → List Instruction
  | _, _, 0 | [], _, _ + 1 => []
  | instruction :: rest, seen, budget + 1 =>
    if rejects defined seen inlineOnly instruction then
      instruction :: scan defined inlineOnly rest (remember seen instruction) budget
    else
      scan defined inlineOnly rest (remember seen instruction) (budget + 1)

-- Collect all definitions before scanning so forward jumps resolve.
def verify (instructions : List Instruction) (inlineOnly : Bool) (budget : Nat) : List Nat :=
  (scan (instructions.foldl remember ∅) inlineOnly instructions ∅ budget).map (·.id)

private def failureStream (defined : Labels) (inlineOnly : Bool) :
    List Instruction → Labels → List Instruction
  | [], _ => []
  | instruction :: rest, seen =>
    let tail := failureStream defined inlineOnly rest (remember seen instruction)
    if rejects defined seen inlineOnly instruction then instruction :: tail else tail

private theorem scan_eq_take (defined : Labels) (inlineOnly : Bool)
    (instructions : List Instruction) (seen : Labels) (budget : Nat) :
    scan defined inlineOnly instructions seen budget =
      (failureStream defined inlineOnly instructions seen).take budget := by
  induction instructions generalizing seen budget with
  | nil => cases budget <;> simp [scan, failureStream]
  | cons instruction rest ih =>
    cases budget with
    | zero => simp [scan]
    | succ budget =>
      simp only [scan, failureStream]
      split <;> simp [ih]

private theorem failureStream_sublist (defined : Labels) (inlineOnly : Bool)
    (instructions : List Instruction) (seen : Labels) :
    (failureStream defined inlineOnly instructions seen).Sublist instructions := by
  induction instructions generalizing seen with
  | nil => simp [failureStream]
  | cons instruction rest ih =>
    simp only [failureStream]
    split
    · exact .cons_cons instruction (ih _)
    · exact .cons instruction (ih _)

theorem verify_preserves_instruction_order (instructions : List Instruction)
    (inlineOnly : Bool) (budget : Nat) :
    (verify instructions inlineOnly budget).Sublist (instructions.map (·.id)) := by
  unfold verify
  rw [scan_eq_take]
  exact ((List.take_sublist _ _).trans (failureStream_sublist _ _ _ _)).map _

theorem verify_length_le_budget (instructions : List Instruction) (inlineOnly : Bool)
    (budget : Nat) : (verify instructions inlineOnly budget).length ≤ budget := by
  simpa only [verify, scan_eq_take, List.length_map, List.length_take] using Nat.min_le_left budget _

end ParserProofs.KIRLabelVerification
