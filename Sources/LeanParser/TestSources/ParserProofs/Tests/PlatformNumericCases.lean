import ParserProofs.PlatformInterop

section
namespace ParserProofs.Tests.ConstantIntegerArithmetic

open ParserProofs.ConstantIntegerArithmetic

private theorem width_le (width : Width) : width.bits ≤ 64 := by
  cases width <;> decide

theorem result_in_signed_range {width : Width} {op : Operation}
    {lhs rhs : BitVec 64} {result : BitVec width.bits}
    (_ : evaluate width op lhs rhs = some result) :
    -2 ^ (width.bits - 1) ≤ result.toInt ∧ result.toInt < 2 ^ (width.bits - 1) :=
  ⟨BitVec.le_toInt result, BitVec.toInt_lt⟩

private theorem narrow_wrapped (width : Width) (value : Int) :
    (value.bmod (2 ^ 64)).bmod (2 ^ width.bits) = value.bmod (2 ^ width.bits) :=
  Int.bmod_bmod_of_dvd (Nat.pow_dvd_pow _ (width_le width))

theorem add_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .add lhs rhs).map BitVec.toInt =
      some ((lhs.toInt + rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_add, narrow_wrapped]

theorem subtract_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .subtract lhs rhs).map BitVec.toInt =
      some ((lhs.toInt - rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_sub, narrow_wrapped]

theorem multiply_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .multiply lhs rhs).map BitVec.toInt =
      some ((lhs.toInt * rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_mul, narrow_wrapped]

theorem fails_iff_zero_divisor (width : Width) (op : Operation) (lhs rhs : BitVec 64) :
    evaluate width op lhs rhs = none ↔ rhs = 0 ∧ (op = .divide ∨ op = .remainder) := by
  cases op <;> by_cases h : rhs = 0 <;> simp [evaluate, h]

theorem division_truncates (width : Width) (lhs rhs : BitVec 64) (h : rhs ≠ 0) :
    (evaluate width .divide lhs rhs).map BitVec.toInt =
      some ((lhs.toInt.tdiv rhs.toInt).bmod (2 ^ width.bits)) := by
  rw [evaluate, ite_eq_right h]
  simp

theorem remainder_truncates (width : Width) (lhs rhs : BitVec 64) (h : rhs ≠ 0) :
    (evaluate width .remainder lhs rhs).map BitVec.toInt =
      some ((lhs.toInt.tmod rhs.toInt).bmod (2 ^ width.bits)) := by
  rw [evaluate, ite_eq_right h]
  simp

theorem shift_count_is_masked (width : Width) (rhs : BitVec 64) :
    shiftCount width rhs = rhs.toNat &&& (width.bits - 1) := by
  cases width
  · exact (Nat.and_two_pow_sub_one_eq_mod rhs.toNat 5).symm
  · exact (Nat.and_two_pow_sub_one_eq_mod rhs.toNat 6).symm

theorem shift_count_in_range (width : Width) (rhs : BitVec 64) :
    shiftCount width rhs < width.bits :=
  Nat.mod_lt _ (by cases width <;> decide)

theorem left_shift_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .shl lhs rhs).map BitVec.toInt =
      some ((lhs.toNat <<< shiftCount width rhs : Int).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_shiftLeft, narrow_wrapped]

theorem arithmetic_shift_preserves_sign_before_narrowing (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .shr lhs rhs).map BitVec.toInt =
      some ((lhs.toInt >>> shiftCount width rhs).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_sshiftRight]

theorem logical_shift_uses_operand_width (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .ushr lhs rhs).map BitVec.toNat =
      some ((lhs.toNat % (2 ^ width.bits)) >>> shiftCount width rhs) := by
  simp [evaluate]

theorem min_divided_by_minus_one (width : Width) :
    (evaluate width .divide (BitVec.ofInt 64 (-2 ^ (width.bits - 1))) (-1)).map BitVec.toInt =
      some (-2 ^ (width.bits - 1)) := by
  cases width <;> decide

theorem min_remainder_by_minus_one (width : Width) :
    (evaluate width .remainder (BitVec.ofInt 64 (-2 ^ (width.bits - 1))) (-1)).map BitVec.toInt =
      some 0 := by
  cases width <;> decide

end ParserProofs.Tests.ConstantIntegerArithmetic

end

section
namespace ParserProofs.Tests.FloatingPointRangeContains

open ParserProofs.FloatingPointRangeContains

example : plan ⟨true, 10, 10, 10, 11, 0⟩ = .floatDirect := by decide
example : plan ⟨true, 10, 11, 10, 11, 17⟩ = .promoteFloatBoundsInclusive := by decide
example : plan ⟨true, 10, 11, 10, 11, 18⟩ = .promoteFloatBoundsExclusive := by decide
example : plan ⟨true, 10, 11, 10, 11, 0⟩ = .truncateValueToFloat := by decide
example : plan ⟨true, 10, 11, 10, 11, 19⟩ = .truncateValueToFloat := by decide
example : plan ⟨true, 11, 10, 10, 11, 0⟩ = .doubleDirect := by decide
example : plan ⟨true, 11, 11, 10, 11, 18⟩ = .doubleDirect := by decide
example : plan ⟨true, 12, 10, 10, 11, 0⟩ = .none := by decide
example : plan ⟨true, 10, 12, 10, 11, 0⟩ = .none := by decide
example : plan ⟨false, 10, 10, 10, 11, 0⟩ = .none := by decide
example : decodePlan (encodePlan .promoteFloatBoundsExclusive) = some .promoteFloatBoundsExclusive := by decide

end ParserProofs.Tests.FloatingPointRangeContains

end
