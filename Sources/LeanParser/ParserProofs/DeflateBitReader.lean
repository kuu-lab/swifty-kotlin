import Std.Tactic.BVDecide

namespace ParserProofs.DeflateBitReader

structure State where
  buffer : UInt64
  bitCount : Nat
  index : Nat

def seek (offset : Nat) : State := ⟨0, 0, offset⟩

def lowBits (buffer count : UInt64) : UInt64 :=
  buffer &&& ((1 <<< count) - 1)

def appendByte (state : State) (byte : UInt8) : State :=
  ⟨state.buffer ||| (byte.toUInt64 <<< state.bitCount.toUInt64), state.bitCount + 8, state.index + 1⟩

def refill (byteAt : Nat → UInt8) (endIndex count : Nat) (state : State) : Nat → State
  | 0 => state
  | fuel + 1 =>
    if state.bitCount < count ∧ state.index < endIndex then
      refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel
    else
      state

def consume (state : State) (count : Nat) : State :=
  ⟨state.buffer >>> count.toUInt64, state.bitCount - count, state.index⟩

def peek (state : State) (count : Nat) : Option UInt64 :=
  if count ≤ state.bitCount then some (lowBits state.buffer count.toUInt64) else none

theorem lowBits_eq_mod (buffer : UInt64) {count : Nat} (width : count ≤ 32) :
    (lowBits buffer count.toUInt64).toNat = buffer.toNat % 2 ^ count := by
  have h64 : count < 64 := by omega
  have hp : 2 ^ count < UInt64.size := Nat.pow_lt_pow_of_lt (by decide) h64
  have hc : count < UInt64.size := by change count < 2 ^ 64; omega
  have shift : ((1 : UInt64) <<< count.toUInt64).toNat = 2 ^ count := by
    rw [UInt64.toNat_shiftLeft]
    change (1 <<< (count % UInt64.size % 64)) % UInt64.size = 2 ^ count
    simp [Nat.mod_eq_of_lt hc, Nat.mod_eq_of_lt h64, Nat.shiftLeft_eq, Nat.mod_eq_of_lt hp]
  have positive : (1 : UInt64) ≤ 1 <<< count.toUInt64 := by
    rw [UInt64.le_iff_toNat_le, shift]
    exact Nat.pow_pos (by decide)
  simp [lowBits, UInt64.toNat_sub_of_le _ _ positive, shift]

theorem appendByte_preserves_low_and_places_byte (state : State) (byte : UInt8)
    (width : state.bitCount < 32)
    (fits : state.buffer >>> state.bitCount.toUInt64 = 0) :
    lowBits (appendByte state byte).buffer state.bitCount.toUInt64 = state.buffer ∧
      (appendByte state byte).buffer >>> state.bitCount.toUInt64 = byte.toUInt64 := by
  have sizeBound : state.bitCount < UInt64.size := by change state.bitCount < 2 ^ 64; omega
  have bounded : state.bitCount.toUInt64 < 32 := by
    change state.bitCount % UInt64.size < 32
    rwa [Nat.mod_eq_of_lt sizeBound]
  have byteBound : byte.toUInt64 < 256 := by
    rw [UInt64.lt_iff_toNat_lt, UInt8.toNat_toUInt64]
    exact byte.toFin.isLt
  simp only [appendByte, lowBits]
  generalize state.buffer = buffer at *
  generalize state.bitCount.toUInt64 = count at *
  generalize byte.toUInt64 = value at *
  bv_decide

theorem refill_preserves_position (byteAt : Nat → UInt8) (endIndex count fuel : Nat)
    (state : State) (inBounds : state.index ≤ endIndex) :
    let next := refill byteAt endIndex count state fuel
    next.index ≤ endIndex ∧ 8 * next.index + state.bitCount = 8 * state.index + next.bitCount := by
  induction fuel generalizing state with
  | zero => exact ⟨inBounds, rfl⟩
  | succ fuel ih =>
    simp only [refill]
    split
    · rename_i h
      have step := ih (appendByte state (byteAt state.index)) (by simp [appendByte]; omega)
      change _ ∧ 8 * (refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel).index
        + state.bitCount = 8 * state.index +
          (refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel).bitCount
      have position := step.2
      change _ + (state.bitCount + 8) = 8 * (state.index + 1) + _ at position
      exact ⟨step.1, by omega⟩
    · exact ⟨inBounds, rfl⟩

theorem refill_reaches_width_or_end (byteAt : Nat → UInt8) (endIndex count fuel : Nat)
    (state : State) (availableFuel : count ≤ state.bitCount + 8 * fuel) :
    let next := refill byteAt endIndex count state fuel
    count ≤ next.bitCount ∨ endIndex ≤ next.index := by
  induction fuel generalizing state with
  | zero =>
    exact Or.inl (show count ≤ state.bitCount by omega)
  | succ fuel ih =>
    simp only [refill]
    split
    · exact ih _ (by simp [appendByte]; omega)
    · omega

theorem consume_advances_position (state : State) (count : Nat) (available : count ≤ state.bitCount)
    (width : count ≤ 32) :
    let next := consume state count
    next.index = state.index ∧ next.bitCount + count = state.bitCount ∧
      next.buffer.toNat = state.buffer.toNat / 2 ^ count := by
  have h64 : count < 64 := by omega
  have hc : count < UInt64.size := by change count < 2 ^ 64; omega
  simp [consume, Nat.sub_add_cancel available, Nat.mod_eq_of_lt hc, Nat.mod_eq_of_lt h64,
    Nat.shiftRight_eq_div_pow]

end ParserProofs.DeflateBitReader
