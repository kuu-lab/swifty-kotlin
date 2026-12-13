import Init.Omega

namespace ParserProofs.ProtoFixed64

inductive ReadError where
  | truncated
  | offsetOutOfRange
  deriving DecidableEq, Repr

def littleEndian (read : Nat → Nat) (start width : Nat) : Nat :=
  (List.range width).foldl
    (fun accumulated index => accumulated + read (start + index) * 256 ^ index) 0

def decode (count : Nat) (read : Nat → Nat) (position : Nat) :
    Except ReadError (Nat × Nat) :=
  if count < position then
    .error .offsetOutOfRange
  else if position + 8 ≤ count then
    .ok (littleEndian read position 8, position + 8)
  else
    .error .truncated

theorem decode_success (count : Nat) (read : Nat → Nat) (position value next : Nat)
    (success : decode count read position = .ok (value, next)) :
    value = littleEndian read position 8 ∧ next = position + 8 ∧ next ≤ count := by
  unfold decode at success
  split at success
  · contradiction
  · split at success
    · next fits =>
      simp only [Except.ok.injEq, Prod.mk.injEq] at success
      exact ⟨success.1.symm, success.2.symm, success.2 ▸ fits⟩
    · contradiction

theorem decode_offset_out_of_range (count : Nat) (read : Nat → Nat) (position : Nat)
    (outside : count < position) :
    decode count read position = .error .offsetOutOfRange := by
  simp [decode, outside]

theorem decode_truncated (count : Nat) (read : Nat → Nat) (position : Nat)
    (inRange : position ≤ count) (short : count < position + 8) :
    decode count read position = .error .truncated := by
  simp [decode, Nat.not_lt.mpr inRange, Nat.not_le.mpr short]

private theorem foldEight (digit : Nat → Nat) :
    (List.range 8).foldl (fun accumulated index => accumulated + digit index) 0 =
      digit 0 + digit 1 + digit 2 + digit 3 + digit 4 + digit 5 + digit 6 + digit 7 := by
  rw [show List.range 8 = [0, 1, 2, 3, 4, 5, 6, 7] by decide]
  simp only [List.foldl_cons, List.foldl_nil, Nat.zero_add]

theorem littleEndian_eight_bytes (read : Nat → Nat) (position : Nat) :
    littleEndian read position 8 =
      read position * 256 ^ 0 +
      read (position + 1) * 256 ^ 1 +
      read (position + 2) * 256 ^ 2 +
      read (position + 3) * 256 ^ 3 +
      read (position + 4) * 256 ^ 4 +
      read (position + 5) * 256 ^ 5 +
      read (position + 6) * 256 ^ 6 +
      read (position + 7) * 256 ^ 7 := by
  exact foldEight (fun index => read (position + index) * 256 ^ index)

theorem littleEndian_fits_uint64 (read : Nat → Nat) (position : Nat)
    (byteBound : ∀ index, read index < 256) :
    littleEndian read position 8 < 2 ^ 64 := by
  rw [littleEndian_eight_bytes]
  have b0 := byteBound position
  have b1 := byteBound (position + 1)
  have b2 := byteBound (position + 2)
  have b3 := byteBound (position + 3)
  have b4 := byteBound (position + 4)
  have b5 := byteBound (position + 5)
  have b6 := byteBound (position + 6)
  have b7 := byteBound (position + 7)
  omega

end ParserProofs.ProtoFixed64
