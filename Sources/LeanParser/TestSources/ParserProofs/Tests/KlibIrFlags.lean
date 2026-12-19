import ParserProofs.KlibIr

namespace ParserProofs.KlibIrFlags

private theorem mask7_fin : ∀ j : Fin 64, (7#64)[j.val] = decide (j.val < 3) := by decide
private theorem mask3_fin : ∀ j : Fin 64, (3#64)[j.val] = decide (j.val < 2) := by decide

private theorem mask7_getElem (i : Nat) (hi : i < 64) :
    (7#64)[i] = decide (i < 3) :=
  mask7_fin ⟨i, hi⟩

private theorem mask3_getElem (i : Nat) (hi : i < 64) :
    (3#64)[i] = decide (i < 2) :=
  mask3_fin ⟨i, hi⟩

/-- A three-bit field starting at bit 1 exactly recovers values encoded by
    shifting them into that field. -/
theorem visibility_field_roundtrip (x : UInt64) :
    x &&& 7 = x → (((x <<< 1) >>> 1) &&& 7) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  have hi' := congrArg (fun v : UInt64 => v.toBitVec[i]) h
  simp only [UInt64.toBitVec_and, UInt64.toBitVec_ofNat, BitVec.getElem_and,
    mask7_getElem, Bool.and_eq_left_iff_imp, decide_eq_true_eq, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_shiftLeft, BitVec.ofNat_eq_ofNat, BitVec.ushiftRight_eq',
    BitVec.getElem_ushiftRight] at hi' ⊢
  grind

/-- A two-bit field starting at bit 4 exactly recovers modality encodings. -/
theorem modality_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 4) >>> 4) &&& 3) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  have hi' := congrArg (fun v : UInt64 => v.toBitVec[i]) h
  simp only [UInt64.toBitVec_and, UInt64.toBitVec_ofNat, BitVec.getElem_and,
    mask3_getElem, Bool.and_eq_left_iff_imp, decide_eq_true_eq, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_shiftLeft, BitVec.ofNat_eq_ofNat, BitVec.ushiftRight_eq',
    BitVec.getElem_ushiftRight] at hi' ⊢
  grind

/-- A three-bit field starting at bit 6 exactly recovers class-kind encodings. -/
theorem class_kind_field_roundtrip (x : UInt64) :
    x &&& 7 = x → (((x <<< 6) >>> 6) &&& 7) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  have hi' := congrArg (fun v : UInt64 => v.toBitVec[i]) h
  simp only [UInt64.toBitVec_and, UInt64.toBitVec_ofNat, BitVec.getElem_and,
    mask7_getElem, Bool.and_eq_left_iff_imp, decide_eq_true_eq, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_shiftLeft, BitVec.ofNat_eq_ofNat, BitVec.ushiftRight_eq',
    BitVec.getElem_ushiftRight] at hi' ⊢
  grind

/-- A two-bit field starting at bit 6 exactly recovers member-kind encodings. -/
theorem member_kind_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 6) >>> 6) &&& 3) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  have hi' := congrArg (fun v : UInt64 => v.toBitVec[i]) h
  simp only [UInt64.toBitVec_and, UInt64.toBitVec_ofNat, BitVec.getElem_and,
    mask3_getElem, Bool.and_eq_left_iff_imp, decide_eq_true_eq, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_shiftLeft, BitVec.ofNat_eq_ofNat, BitVec.ushiftRight_eq',
    BitVec.getElem_ushiftRight] at hi' ⊢
  grind

/-- A two-bit field starting at bit 1 exactly recovers variance encodings. -/
theorem variance_field_roundtrip (x : UInt64) :
    x &&& 3 = x → (((x <<< 1) >>> 1) &&& 3) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  have hi' := congrArg (fun v : UInt64 => v.toBitVec[i]) h
  simp only [UInt64.toBitVec_and, UInt64.toBitVec_ofNat, BitVec.getElem_and,
    mask3_getElem, Bool.and_eq_left_iff_imp, decide_eq_true_eq, UInt64.toBitVec_shiftRight,
    UInt64.toBitVec_shiftLeft, BitVec.ofNat_eq_ofNat, BitVec.ushiftRight_eq',
    BitVec.getElem_ushiftRight] at hi' ⊢
  grind

/-- Neighbouring bits do not leak across the boundaries of the declaration
    boolean range used by these decoders. -/
theorem boolean_bit_isolated :
    (((1 : UInt64) <<< 10) >>> 9) &&& 1 = 0 ∧
    (((1 : UInt64) <<< 10) >>> 10) &&& 1 = 1 ∧
    (((1 : UInt64) <<< 10) >>> 11) &&& 1 = 0 := by
  decide

end ParserProofs.KlibIrFlags
