/-
  DEFLATE backward-reference copying.

  A backward reference is specified by an already-decoded length and distance.
  The copy source is the distance-length suffix of the bytes emitted so far.
  Because the source window advances while bytes are appended, a copy with
  `length > distance` intentionally reads bytes produced earlier by the same
  copy.
-/

set_option warningAsError true

namespace ParserProofs.KlibBackReferenceCopy

inductive BackrefError where
  | distanceExceedsOutput
  | outputLimit
  deriving DecidableEq, Repr

/-- Validation order matches the production inflater: an impossible distance
    is a corrupt stream even when the declared output size would also be too
    small, while a valid copy that does not fit is a size error. -/
def validateBackref (outputCount length distance remaining : Nat) : Except BackrefError Unit :=
  if distance = 0 ∨ outputCount < distance then
    .error .distanceExceedsOutput
  else if remaining < length then
    .error .outputLimit
  else
    .ok ()

/-- Copy `fuel` bytes from the moving window whose original contents are
    `tail`. The invariant is `tail.length = distance`. Relative to that
    window followed by the bytes already copied, the next source index is
    exactly `copied.length`: the first `tail.length` positions are the original
    window and later positions are bytes produced by this copy. -/
def copyLoop (tail : List UInt8) : Nat → List UInt8 → List UInt8
  | 0, copied => copied
  | fuel + 1, copied =>
    let byte := (tail ++ copied)[copied.length]!
    copyLoop tail fuel (copied ++ [byte])

def copyBytes (tail : List UInt8) (length : Nat) : List UInt8 :=
  copyLoop tail length []

/-- Pure product-level model. `output` is the complete byte prefix emitted
    before this reference. Only the first `min distance length` bytes of the
    distance-length suffix can be read: positions beyond that are produced by
    this copy itself. -/
def copyFromOutput (output : List UInt8) (length distance : Nat) : List UInt8 :=
  copyBytes ((output.drop (output.length - distance)).take (min distance length)) length

theorem validateBackref_success_bounds {outputCount length distance remaining : Nat}
    (valid : validateBackref outputCount length distance remaining = .ok ()) :
    distance ≠ 0 ∧ distance ≤ outputCount ∧ length ≤ remaining := by
  unfold validateBackref at valid
  split at valid <;> try contradiction
  split at valid <;> try contradiction
  rename_i distanceValid limitValid
  simp at distanceValid
  obtain ⟨distanceNonzero, distanceFits⟩ := distanceValid
  exact ⟨distanceNonzero, distanceFits, Nat.le_of_not_gt limitValid⟩

theorem copyLoop_length (tail : List UInt8) (fuel : Nat) (copied : List UInt8) :
    (copyLoop tail fuel copied).length = copied.length + fuel := by
  induction fuel generalizing copied with
  | zero => simp [copyLoop]
  | succ fuel ih =>
    unfold copyLoop
    rw [ih]
    simp [List.length_append]
    omega

theorem copyBytes_length (tail : List UInt8) (length : Nat) :
    (copyBytes tail length).length = length := by
  simp [copyBytes, copyLoop_length]

theorem copyLoop_prefix_exists (tail : List UInt8) (fuel : Nat) (copied : List UInt8) :
    ∃ rest, copyLoop tail fuel copied = copied ++ rest := by
  induction fuel generalizing copied with
  | zero =>
    exact ⟨[], by simp [copyLoop]⟩
  | succ fuel ih =>
    unfold copyLoop
    obtain ⟨rest, extended⟩ := ih (copied ++ [(tail ++ copied)[copied.length]!])
    refine ⟨((tail ++ copied)[copied.length]! :: rest), ?_⟩
    rw [extended]
    simp [List.append_assoc]

/-- The moving-window source used by `copyLoop` is the byte `distance` places
    before the append position in the original output. If the original output
    is `pre ++ tail` with `tail.length = distance`, then at append position
    `output.length + copied.length` the distance-back index is
    `output.length + copied.length - tail.length`. Stripping the invariant
    `pre` leaves exactly `copied.length` in `tail ++ copied`, which is the
    index used by the recursive implementation. -/
theorem copyLoop_step_matches_original_output
    (pre tail copied : List UInt8) :
    (tail ++ copied)[copied.length]? =
      ((pre ++ tail) ++ copied)[((pre ++ tail).length + copied.length - tail.length)]? := by
  have indexEq : (pre ++ tail).length + copied.length - tail.length = pre.length + copied.length := by
    simp [List.length_append]
    omega
  rw [indexEq]
  rw [List.append_assoc]
  rw [List.getElem?_append_right (l₁ := pre) (l₂ := tail ++ copied) (i := pre.length + copied.length) (by omega)]
  have stripIndex : pre.length + copied.length - pre.length = copied.length := by omega
  rw [stripIndex]

theorem copyFromOutput_length (output : List UInt8) (length distance : Nat) :
    (copyFromOutput output length distance).length = length := by
  simp [copyFromOutput, copyBytes_length]

theorem copyFromOutput_preserves_prefix (output : List UInt8) (length distance : Nat) :
    ∃ copied, output ++ copyFromOutput output length distance = output ++ copied ∧
      copied.length = length := by
  exact ⟨copyFromOutput output length distance, rfl, copyFromOutput_length output length distance⟩

/-- RFC 1951 overlap examples, including the run-length case distance = 1 and
    a copy whose length exceeds its distance. -/
theorem copy_overlap_examples :
    copyFromOutput [0x41] 4 1 = [0x41, 0x41, 0x41, 0x41] ∧
    copyFromOutput [0x61, 0x62, 0x63] 5 2 = [0x62, 0x63, 0x62, 0x63, 0x62] := by
  native_decide

theorem validation_examples :
    validateBackref 0 1 1 10 = .error .distanceExceedsOutput ∧
    validateBackref 2 3 2 2 = .error .outputLimit ∧
    validateBackref 2 3 2 3 = .ok () := by
  exact ⟨rfl, rfl, rfl⟩

end ParserProofs.KlibBackReferenceCopy
