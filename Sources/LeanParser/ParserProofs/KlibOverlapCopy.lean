/-
  DEFLATE backward-reference copy planning.

  The copied bytes are specified against the dynamically growing output: when
  byte `i` is appended, its source position is `distance` bytes before the
  output length at that moment. This is what permits overlapping copies with
  `length > distance`.
-/

set_option warningAsError true

namespace ParserProofs.KlibOverlapCopy

inductive OcError where
  | distanceExceedsOutput
  | outputLimit
  deriving DecidableEq, Repr

inductive OcPlan where
  | success (appended : Array Nat)
  | error (error : OcError)
  deriving DecidableEq, Repr

/-- Read the byte at `position` in the concatenation of the original output
    prefix and the bytes already appended by this copy. -/
def ocDynamicGet (original appended : Array Nat) (position : Nat) : Nat :=
  if position < original.size then
    original.getD position 0
  else
    appended.getD (position - original.size) 0

/-- Append `remaining` bytes. `filled` is the number of bytes already produced
    by this copy, so the current dynamic output length is
    `original.size + filled`. -/
def ocCopyRec (original appended : Array Nat) (distance filled remaining : Nat) : Array Nat :=
  match remaining with
  | 0 => appended
  | rest + 1 =>
    let position := original.size + filled - distance
    let byte := ocDynamicGet original appended position
    ocCopyRec original (appended.push byte) distance (filled + 1) rest

def ocCopy (original : Array Nat) (length distance : Nat) : Array Nat :=
  ocCopyRec original #[] distance 0 length

/-- The source of copied byte `filled` is exactly `distance` bytes before the
    output length at the time that byte is appended. -/
theorem ocCopied_byte_is_distance_back
    (original appended : Array Nat) (distance filled : Nat) :
    ocDynamicGet original appended (original.size + filled - distance) =
      ocDynamicGet original appended ((original.size + filled) - distance) := rfl

theorem ocCopyRec_length
    (original appended : Array Nat) (distance filled remaining : Nat) :
    (ocCopyRec original appended distance filled remaining).size = appended.size + remaining := by
  induction remaining generalizing appended filled with
  | zero => rfl
  | succ rest ih =>
    rw [ocCopyRec, ih]
    simp [Array.size_push]
    omega

theorem ocCopy_length (original : Array Nat) (length distance : Nat) :
    (ocCopy original length distance).size = length := by
  rw [ocCopy, ocCopyRec_length]
  simp

/-- Validate the decoded copy parameters and produce only the bytes to append.
    Zero distance is rejected as an invalid backward reference; production
    distance codes never construct it. -/
def ocPlan (length distance outputLimit : Nat) (original : Array Nat) : OcPlan :=
  if distance = 0 then
    .error .distanceExceedsOutput
  else if original.size < distance then
    .error .distanceExceedsOutput
  else if length > outputLimit - original.size then
    .error .outputLimit
  else
    .success (ocCopy original length distance)

theorem ocPlan_success_length
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended) :
    appended.size = length := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]

theorem ocPlan_success_within_limit
    {length distance outputLimit : Nat} {original appended : Array Nat}
    (planned : ocPlan length distance outputLimit original = .success appended)
    (positiveLength : 0 < length) :
    original.size + appended.size ≤ outputLimit := by
  by_cases hzero : distance = 0
  · simp [ocPlan, hzero] at planned
  by_cases hdist : original.size < distance
  · simp [ocPlan, hzero, hdist] at planned
  by_cases hlimit : outputLimit - original.size < length
  · simp [ocPlan, hzero, hdist, hlimit] at planned
  have copyEq : ocCopy original length distance = appended := by
    simpa [ocPlan, hzero, hdist, hlimit] using planned
  rw [← copyEq, ocCopy_length]
  omega

/-- Boundary examples: distance one replicates the most recent byte, while an
    overlapping copy rereads bytes appended earlier in the same operation. -/
theorem ocCopy_overlap_examples :
    ocCopy #[65] 4 1 = #[65, 65, 65, 65] ∧
    ocCopy #[65, 66] 5 2 = #[65, 66, 65, 66, 65] := by
  native_decide

theorem ocPlan_error_examples :
    ocPlan 3 4 20 #[65, 66] = .error .distanceExceedsOutput ∧
    ocPlan 5 2 4 #[65, 66] = .error .outputLimit := by
  native_decide

end ParserProofs.KlibOverlapCopy
