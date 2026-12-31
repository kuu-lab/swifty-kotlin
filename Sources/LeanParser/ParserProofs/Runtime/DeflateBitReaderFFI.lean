import ParserProofs.DeflatePlans

namespace ParserProofs.Runtime.DeflateBitReaderFFI

open ParserProofs.DeflateBitReader

-- Only the next fuel bytes can affect a refill. In particular, truncating the
-- input to the four-byte window preserves both the state and partial EOF.
theorem refillWindow (read window : Nat → UInt8) (endIndex count fuel : Nat)
    (state : State)
    (matchesWindow : ∀ i, state.index ≤ i → i < min endIndex (state.index + fuel) →
      window i = read i) :
    refill window (min endIndex (state.index + fuel)) count state fuel =
      refill read endIndex count state fuel := by
  induction fuel generalizing state with
  | zero => rfl
  | succ fuel ih =>
    rw [refill, refill]
    split
    · rename_i h
      rw [ite_eq_left (by omega), matchesWindow state.index (by omega) h.2]
      have step := ih (appendByte state (read state.index)) (by
        simp only [appendByte]
        intro i lo hi
        apply matchesWindow <;> omega)
      simpa only [appendByte, Nat.add_assoc, Nat.add_comm 1 fuel] using step
    · rw [ite_eq_right (by omega)]

@[extern "kswiftk_lean_deflate_bit_reader_finish"]
opaque finish (output index bitCount : USize) (buffer value : UInt64) : BaseIO UInt64

-- @describe borrowedQueryScan ParserProofs.Runtime.DeflateBitReaderFFI.scan ParserProofs.Runtime.DeflateBitReaderFFI.finish
@[export kswiftk_lean_deflate_bit_reader_scan]
def scan (output : USize) (window : UInt32) (available : UInt8) (index bitCount : USize)
    (buffer : UInt64) (operation : UInt8) (argument : USize) : BaseIO UInt64 := do
  let state : State := ⟨buffer, bitCount.toNat, index.toNat⟩
  let count := argument.toNat
  if operation == 2 then
    let next := consume state count
    return ← finish output index next.bitCount.toUSize next.buffer 0
  if operation == 3 then
    let next := seek count
    return ← finish output next.index.toUSize next.bitCount.toUSize next.buffer 0
  let byteAt := fun (i : Nat) => (window >>> ((i - state.index).toUInt32 * 8)).toUInt8
  let filled := refill byteAt (state.index + available.toNat) count state 4
  match peek filled count with
  | none => finish output filled.index.toUSize filled.bitCount.toUSize filled.buffer 0xffffffffffffffff
  | some value =>
    let next := if operation == 1 then consume filled count else filled
    finish output next.index.toUSize next.bitCount.toUSize next.buffer value

end ParserProofs.Runtime.DeflateBitReaderFFI
