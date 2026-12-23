import ParserProofs.Runtime.KlibChunkIndexRuntime
import Std.Tactic.BVDecide

namespace ParserProofs.Runtime.KlibChunkInt32

theorem valid_iff_legacy_bounds (input : Input) :
    let offset := input.offsetBits.toInt64.toInt
    let count : Int := input.byteCount.toNat
    (run input).valid = true ↔ 0 ≤ offset ∧ 4 ≤ count ∧ offset ≤ count - 4 := by
  dsimp
  simp only [run]
  split <;> simp only [Bool.false_eq_true, true_iff, false_iff]
  all_goals omega

theorem negative_or_truncated (input : Input)
    (h : input.offsetBits.toInt64.toInt < 0 ∨
      (input.byteCount.toNat : Int) < input.offsetBits.toInt64.toInt + 4) :
    (run input).valid = false := by
  have outside : ¬ (0 ≤ input.offsetBits.toInt64.toInt ∧
      input.offsetBits.toInt64.toInt + 4 ≤ (input.byteCount.toNat : Int)) := by omega
  simp [run, outside]

theorem valid_bits_big_endian (input : Input) (h : (run input).valid = true) :
    (run input).bits.toBitVec =
      input.first.toBitVec ++ (input.second.toBitVec ++ (input.third.toBitVec ++ input.fourth.toBitVec)) := by
  have bounds : 0 ≤ input.offsetBits.toInt64.toInt ∧
      input.offsetBits.toInt64.toInt + 4 ≤ (input.byteCount.toNat : Int) := by
    have := (valid_iff_legacy_bounds input).mp h
    omega
  rcases input with ⟨_, _, first, second, third, fourth⟩
  simp only [run, ite_eq_left bounds, UInt32.toBitVec_or, UInt32.toBitVec_shiftLeft, UInt8.toBitVec_toUInt32]
  bv_decide

theorem valid_signed_value (input : Input) (h : (run input).valid = true) :
    let bits : Int := (run input).bits.toNat
    (run input).bits.toInt32.toInt =
      if input.first.toBitVec.msb then bits - 4294967296 else bits := by
  change (run input).bits.toBitVec.toInt =
    (if input.first.toBitVec.msb then _ else _)
  rw [BitVec.toInt_eq_msb_cond]
  have sign : (run input).bits.toBitVec.msb = input.first.toBitVec.msb := by
    rw [valid_bits_big_endian input h, BitVec.msb_append]
    rfl
  rw [sign]
  rfl

end ParserProofs.Runtime.KlibChunkInt32
