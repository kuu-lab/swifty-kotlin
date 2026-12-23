import ParserProofs.KlibBinary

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

namespace ParserProofs.Tests.KlibBinaryEncodingExamples

open ParserProofs.KlibBinaryEncoding

example : decodeLattice 0 = ⟨0, 0⟩ := by decide
example : decodeLattice 1 = ⟨1, 0⟩ := by decide
example : decodeLattice 2 = ⟨0, 1⟩ := by decide
example : decodeLattice 0xFFFFFFFFFFFFFFFF = ⟨0xFFFFFFFF, 0xFFFFFFFF⟩ := by decide
example : decodeCoordinates 0 false = ⟨0, 0⟩ := by decide
example : zigzagDecode32 0 = 0 := by decide
example : zigzagDecode32 1 = 0xFFFFFFFF := by decide
example : zigzagDecode32 2 = 1 := by decide
example : zigzagDecode32 3 = 0xFFFFFFFE := by decide


example : decodeTypeProjection 0 = ⟨true, 2, 0⟩ := by decide
example : decodeTypeProjection 1 = ⟨false, 0, 0⟩ := by decide
example : decodeTypeProjection 2 = ⟨false, 1, 0⟩ := by decide
example : decodeTypeProjection 3 = ⟨false, 2, 0⟩ := by decide
example : decodeTypeProjection 4 = ⟨false, 2, 1⟩ := by decide
example : decodeTypeProjection 8 = ⟨false, 2, 2⟩ := by decide
example : decodeTypeProjection 21 = ⟨false, 0, 5⟩ := by decide
example : decodeTypeProjection 22 = ⟨false, 1, 5⟩ := by decide
example : decodeTypeProjection 23 = ⟨false, 2, 5⟩ := by decide
example : decodeTypeProjection 0xFFFFFFFFFFFFFFFF = ⟨false, 2, 0xFFFFFFFF⟩ := by decide
example : decodeTypeProjection 0x8000000000000000 = ⟨false, 2, 0⟩ := by decide
example : decodeTypeProjection 0x8000000000000003 = ⟨false, 2, 0⟩ := by decide

end ParserProofs.Tests.KlibBinaryEncodingExamples

namespace ParserProofs.Tests.KlibStoredBlock

open ParserProofs.KlibStoredBlock

example : plan {
  bitCount := 5, index := 1, inputCount := 7, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .ok { alignedPosition := 1, length := 2, copyStart := 5, copyEnd := 7, nextPosition := 7 } := rfl

example : plan {
  bitCount := 5, index := 1, inputCount := 6, outputRemaining := 2,
  lenLo := 2, lenHi := 0, nlenLo := 253, nlenHi := 255
} = .error .truncatedInput := rfl

end ParserProofs.Tests.KlibStoredBlock
