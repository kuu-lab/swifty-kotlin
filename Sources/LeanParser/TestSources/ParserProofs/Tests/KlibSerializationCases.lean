import ParserProofs.Runtime.KlibChunkIndexRuntime
import Std.Tactic.BVDecide
import ParserProofs.BinaryWireEncoding
import ParserProofs.KlibBinary
import Batteries.Tactic.OpenPrivate
import ParserProofs.KlibIr
import ParserProofs.Runtime.KlibIrPlanToRuntime
import ParserProofs.Runtime.KlibLinkageAndManifestRuntime

namespace ParserProofs.Tests.KlibCompatibility

#guard ParserProofs.KlibCompatibility.versionLE ⟨2^130, 0, 9⟩ ⟨2^130, 0, 9⟩
#guard !(ParserProofs.KlibCompatibility.versionLE ⟨2^130, 0, 10⟩ ⟨2^130, 0, 9⟩)
#guard ParserProofs.KlibCompatibility.versionLE ⟨1, 2^130, 2^130⟩ ⟨2, 0, 0⟩
#guard ParserProofs.KlibCompatibility.versionLE ⟨2, 1, 2^130⟩ ⟨2, 2, 0⟩
#guard !(ParserProofs.KlibCompatibility.versionLE ⟨2, 2, 0⟩ ⟨2, 1, 2^130⟩)

private def compatibilityWire (words : Array UInt64) : UInt64 × UInt64 :=
  let result := ParserProofs.Runtime.KlibCompatibility.run ⟨words⟩
  (result.status, result.reason)

#guard compatibilityWire #[1, 5, 50, 46, 51, 46, 48, 0, 0] == (0, 0)
#guard compatibilityWire #[1, 5, 50, 46, 52, 46, 48, 0, 0] == (0, 0)
#guard compatibilityWire #[1, 5, 50, 46, 50, 46, 57, 0, 0] == (1, 3)
#guard compatibilityWire #[1, 5, 50, 46, 52, 46, 49, 0, 0] == (1, 3)
#guard compatibilityWire #[1, 5, 50, 46, 52, 46, 48, 1, 1, 51] == (1, 4)
#guard compatibilityWire #[1, 5, 50, 46, 52, 46, 49, 1, 1, 51] == (1, 3)

end ParserProofs.Tests.KlibCompatibility

/- Original module: KlibChunkInt32. -/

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

/- Original module: KlibUVarint. -/

namespace ParserProofs.Tests.KlibUVarint

private def decode (bytes : List Nat) : ProtoVarint.Result :=
  ProtoVarint.decodeUInt32 ⟨bytes.length, fun index => bytes[index]?.getD 0⟩

example : decode [] = .truncated 0 := by decide
example : decode [150, 1, 255] = .success 150 2 := by decide
example : decode [128, 128, 128, 128] = .truncated 4 := by decide
example : decode [128, 128, 128, 128, 0] = .success 0 5 := by decide
example : decode [255, 255, 255, 255, 15] = .success (2^32 - 1) 5 := by decide
example : decode [128, 128, 128, 128, 16] = .overflow 5 := by decide
example : decode [128, 128, 128, 128, 128, 0] = .overflow 5 := by decide

end ParserProofs.Tests.KlibUVarint

/- Original module: KlibBinaryEncoding. -/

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

/- Original module: KlibIrFlagExamples. -/

namespace ParserProofs.Tests.KlibIrFlagExamples

section

open ParserProofs.KlibIrFlags

example : (decode ((0 : UInt64) <<< 1)).visibility = .internal := by decide
example : (decode ((1 : UInt64) <<< 1)).visibility = .«private» := by decide
example : (decode ((2 : UInt64) <<< 1)).visibility = .«protected» := by decide
example : (decode ((3 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((4 : UInt64) <<< 1)).visibility = .privateToThis := by decide
example : (decode ((5 : UInt64) <<< 1)).visibility = .local := by decide
example : (decode ((6 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((7 : UInt64) <<< 1)).visibility = .«public» := by decide

example : (decode ((0 : UInt64) <<< 4)).modality = .final := by decide
example : (decode ((1 : UInt64) <<< 4)).modality = .open := by decide
example : (decode ((2 : UInt64) <<< 4)).modality = .abstract := by decide
example : (decode ((3 : UInt64) <<< 4)).modality = .sealed := by decide

example : (decode ((0 : UInt64) <<< 6)).classKind = .«class» := by decide
example : (decode ((1 : UInt64) <<< 6)).classKind = .interface := by decide
example : (decode ((2 : UInt64) <<< 6)).classKind = .enumClass := by decide
example : (decode ((3 : UInt64) <<< 6)).classKind = .enumEntry := by decide
example : (decode ((4 : UInt64) <<< 6)).classKind = .annotationClass := by decide
example : (decode ((5 : UInt64) <<< 6)).classKind = .object := by decide
example : (decode ((6 : UInt64) <<< 6)).classKind = .companionObject := by decide
example : (decode ((7 : UInt64) <<< 6)).classKind = .«class» := by decide

example : (decode ((0 : UInt64) <<< 6)).memberKind = .declaration := by decide
example : (decode ((1 : UInt64) <<< 6)).memberKind = .fakeOverride := by decide
example : (decode ((2 : UInt64) <<< 6)).memberKind = .delegation := by decide
example : (decode ((3 : UInt64) <<< 6)).memberKind = .synthesized := by decide

example : (decode ((0 : UInt64) <<< 1)).typeParameterVariance = .«in» := by decide
example : (decode ((1 : UInt64) <<< 1)).typeParameterVariance = .out := by decide
example : (decode ((2 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide
example : (decode ((3 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide

example : (decode ((1 : UInt64) <<< 10)).isData = true := by decide
example : (decode ((1 : UInt64) <<< 10)).isInline = true := by decide
example : (decode ((1 : UInt64) <<< 9)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 11)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 15)).hasNonStableParameterNames = true := by decide
example : (decode ((1 : UInt64) <<< 15)).isPrimaryConstructor = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isOperator = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isVar = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isInlineAccessor = true := by decide
example : (decode ((1 : UInt64) <<< 16)).isExpectProperty = true := by decide
example : (decode ((1 : UInt64) <<< 16)).hasNonStableParameterNames = false := by decide

end

end ParserProofs.Tests.KlibIrFlagExamples

namespace ParserProofs.Tests.KlibLambdaCaptures

open ParserProofs.KlibLambdaCaptures
open private captured addEdge from ParserProofs.KlibIr

example :
    captureSignatures 4 0
      [{ source := 0, target := 1 }, { source := 1, target := 0 }]
      [{ body := 1, signature := 7 }, { body := 1, signature := 3 }, { body := 0, signature := 5 }]
      [3, 5, 7, 9] = [3, 5, 7] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

example :
    captureSignatures 3 0
      [{ source := 0, target := 0 }]
      [{ body := 0, signature := 4 }] [4] = [4] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

private def wire (words : Array UInt64) : UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.KlibLambdaCaptures.run ⟨words⟩
  (result.valid, result.captures)

private def cycleWire : Array UInt64 :=
  #[1, 0, 4, 2, 3, 4, 0, 1, 1, 0, 1, 7, 1, 3, 0, 5, 3, 5, 7, 9]

#guard wire cycleWire == (1, #[3, 5, 7])
#guard wire #[1, 0, 2, 0, 0, 0] == (1, #[])
#guard wire #[1, 0, 2, 0, 2, 1, 0, 0xffffffffffffffff, 0, 0xffffffffffffffff, 0xffffffffffffffff] ==
  (1, #[0xffffffffffffffff])
#guard wire #[0, 0xffffffffffffffff, 0xffffffffffffffff, 0, 0, 0] == (1, #[])
#guard wire ((cycleWire.setIfInBounds 0 0).setIfInBounds 1 0xffffffffffffffff) == (1, #[])
#guard
  ([#[], #[1, 0, 1, 0, 0, 0], cycleWire.push 0, cycleWire.extract 0 19,
    cycleWire.setIfInBounds 0 2, cycleWire.setIfInBounds 1 3, cycleWire.setIfInBounds 2 0,
    cycleWire.setIfInBounds 3 0xffffffffffffffff, cycleWire.setIfInBounds 4 0xffffffffffffffff,
    cycleWire.setIfInBounds 5 0xffffffffffffffff, cycleWire.setIfInBounds 6 3,
    cycleWire.setIfInBounds 7 3, (cycleWire.setIfInBounds 8 0).setIfInBounds 9 1,
    cycleWire.setIfInBounds 10 3, cycleWire.setIfInBounds 17 3, cycleWire.setIfInBounds 17 2,
    (cycleWire.setIfInBounds 0 0).setIfInBounds 17 3, (cycleWire.setIfInBounds 0 0).push 0] :
    List (Array UInt64)).all fun words => wire words == (0, #[])

end ParserProofs.Tests.KlibLambdaCaptures

namespace ParserProofs.Tests.KlibCallableSignature

open ParserProofs.KlibCallableSignature

example : render true (some "Lfixtures.Owner<T0>;") #["C", "F0<U>"] #["Q<I>"] "U" =
    "SF1<C2<C,F0<U>>,RLfixtures.Owner<T0>;,Q<I>,U>" := by decide

end ParserProofs.Tests.KlibCallableSignature


namespace ParserProofs.Tests.KlibFunctionTypeShape

#guard ParserProofs.KlibFunctionTypeShape.findArity [5, 300, 300, 7] [51, 48, 48] == some 300
#guard ParserProofs.KlibFunctionTypeShape.findArity [255, 1, 0] [48, 49] == none
#guard ParserProofs.KlibFunctionTypeShape.findArity [] [48] == none

private def shapeWire (units : Array UInt64) : UInt64 × UInt64 × UInt64 :=
  let result := ParserProofs.Runtime.KlibFunctionTypeShape.run ⟨units⟩
  (result.status, result.arity, result.isSuspend)

private def shapeUnits (name : String) : Array UInt64 :=
  name.toUTF8.data.map UInt8.toUInt64

#guard shapeWire (shapeUnits "kotlin.Function0") == (1, 0, 0)
#guard shapeWire (shapeUnits "kotlin.Function255") == (1, 255, 0)
#guard shapeWire (shapeUnits "kotlin.coroutines.SuspendFunction255") == (1, 255, 1)
#guard shapeWire (shapeUnits "kotlin.Function256") == (0, 0, 0)
#guard shapeWire (shapeUnits "kotlin.Function01") == (0, 0, 0)
#guard shapeWire (shapeUnits "kotlin.Function") == (0, 0, 0)
#guard shapeWire ((shapeUnits "kotlin.Function").push 0xffffffffffffffff) == (0, 0, 0)
#guard shapeWire #[] == (0, 0, 0)

end ParserProofs.Tests.KlibFunctionTypeShape

/- Original module: KlibIrFlags. -/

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
