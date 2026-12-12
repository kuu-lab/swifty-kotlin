import Init.Omega

namespace ParserProofs.JVMClassCursor

inductive Width where
  | u1 | u2 | u4

def Width.byteCount : Width → Nat
  | .u1 => 1
  | .u2 => 2
  | .u4 => 4

def decode (byteAt : Nat → UInt8) (offset : Nat) : Width → Nat
  | .u1 => (byteAt offset).toNat
  | .u2 => (byteAt offset).toNat * 256 + (byteAt (offset + 1)).toNat
  | .u4 => (byteAt offset).toNat * 16777216 + (byteAt (offset + 1)).toNat * 65536
      + (byteAt (offset + 2)).toNat * 256 + (byteAt (offset + 3)).toNat

def read (width : Width) (size : Nat) (byteAt : Nat → UInt8) (offset : Nat) :
    Option Nat × Nat :=
  if width.byteCount ≤ size - offset then
    (some (decode byteAt offset width), offset + width.byteCount)
  else
    (none, max offset size)

def skip (size offset : Nat) (distance : Int) : Option Nat × Nat :=
  if 0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size then
    (some 0, offset + distance.toNat)
  else
    (none, offset)

theorem readU2BigEndian (size offset : Nat) (byteAt : Nat → UInt8)
    (fits : offset + 2 ≤ size) :
    read .u2 size byteAt offset =
      (some ((byteAt offset).toNat * 256 + (byteAt (offset + 1)).toNat), offset + 2) := by
  have available : 2 ≤ size - offset := by omega
  simp [read, Width.byteCount, available, decode]

theorem readU4BigEndian (size offset : Nat) (byteAt : Nat → UInt8)
    (fits : offset + 4 ≤ size) :
    read .u4 size byteAt offset =
      (some ((byteAt offset).toNat * 256 ^ 3 + (byteAt (offset + 1)).toNat * 256 ^ 2
        + (byteAt (offset + 2)).toNat * 256 + (byteAt (offset + 3)).toNat), offset + 4) := by
  have available : 4 ≤ size - offset := by omega
  simp [read, Width.byteCount, available, decode]

theorem decodeFitsUInt32 (width : Width) (byteAt : Nat → UInt8) (offset : Nat) :
    decode byteAt offset width < 2 ^ 32 := by
  have a := (byteAt offset).toNat_lt
  have b := (byteAt (offset + 1)).toNat_lt
  have c := (byteAt (offset + 2)).toNat_lt
  have d := (byteAt (offset + 3)).toNat_lt
  cases width <;> simp only [decode] <;> omega

theorem readEOF (width : Width) (size offset : Nat) (byteAt : Nat → UInt8)
    (truncated : size - offset < width.byteCount) :
    read width size byteAt offset = (none, offset + (size - offset)) := by
  simp [read, Nat.not_le_of_lt truncated]
  omega

theorem skipNegative (size offset : Nat) (distance : Int) (negative : distance < 0) :
    skip size offset distance = (none, offset) := by
  have invalid : ¬ (0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size) := by
    omega
  simp only [skip, ite_eq_right invalid]

theorem skipOverrun (size offset : Nat) (distance : Int)
    (overrun : size < offset + distance.toNat) :
    skip size offset distance = (none, offset) := by
  have invalid : ¬ (0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size) := by
    omega
  simp only [skip, ite_eq_right invalid]

theorem skipFits (size offset : Nat) (distance : Int) (nonnegative : 0 ≤ distance)
    (fits : offset + distance.toNat ≤ size) :
    skip size offset distance = (some 0, offset + distance.toNat) := by
  have within : offset ≤ size := by omega
  have available : distance.toNat ≤ size - offset := by omega
  simp [skip, nonnegative, within, available]

end ParserProofs.JVMClassCursor
