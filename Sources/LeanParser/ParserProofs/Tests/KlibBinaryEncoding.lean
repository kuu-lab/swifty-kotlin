import ParserProofs.KlibBinaryEncoding

namespace ParserProofs.KlibBinaryEncoding

private theorem mask3_fin : ∀ j : Fin 64, (3#64)[j.val] = decide (j.val < 2) := by decide
private theorem mask3_getLsbD_fin : ∀ j : Fin 64, (3#64).getLsbD j.val = decide (j.val < 2) := by decide

private theorem mask3_getElem (i : Nat) (hi : i < 64) :
    (3#64)[i] = decide (i < 2) :=
  mask3_fin ⟨i, hi⟩

private theorem mask3_getLsbD (i : Nat) :
    (3#64).getLsbD i = decide (i < 2) := by
  by_cases h : i < 64
  · exact mask3_getLsbD_fin ⟨i, h⟩
  · have hge : 64 ≤ i := by omega
    simp [BitVec.getLsbD_of_ge _ _ hge]
    omega

/-- The low two bits of an encoded projection survive the packing exactly:
    bits at positions 2 and above never collide with the variance ordinal. -/
theorem typeProjection_low_roundtrip (t : UInt32) (enc : UInt64) :
    (((t.toUInt64 <<< 2) ||| (enc &&& 3)) &&& 3) = enc &&& 3 := by
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  simp [mask3_getElem]
  grind

/-- Any value whose upper 32 bits are zero — in particular every zero-extended
    `UInt32` type index — roundtrips through the `(index << 2) | ordinal`
    packing and the `(code >>> 2)` recovery. -/
theorem typeProjection_index_roundtrip (x : UInt64) (enc : UInt64) :
    (x >>> 32) = 0 → (((x <<< 2) ||| (enc &&& 3)) >>> 2) = x := by
  intro h
  apply UInt64.eq_of_toBitVec_eq
  ext i hi
  by_cases hlt : i + 2 < 64
  · simp [mask3_getLsbD]
    grind
  · have hhi := congrArg (fun v : UInt64 => v.toBitVec[i - 32]) h
    simp at hhi ⊢
    grind

/-- A nonzero encoded variance ordinal makes the packed code nonzero, so the
    `*` case and valid `.type` encodings never overlap. -/
theorem typeProjection_nonzero_when_low_nonzero (t : UInt32) (enc : UInt64) :
    ¬ (enc &&& 3 = 0) → ¬ (((t.toUInt64 <<< 2) ||| (enc &&& 3)) = 0) := by
  intro hne heq
  apply hne
  have h := congrArg (· &&& (3 : UInt64)) heq
  rw [typeProjection_low_roundtrip] at h
  simpa using h

end ParserProofs.KlibBinaryEncoding
