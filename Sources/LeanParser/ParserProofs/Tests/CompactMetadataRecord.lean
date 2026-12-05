import ParserProofs.CompactMetadataIndex
import ParserProofs.Runtime.CompactMetadataRecordEncode
import ParserProofs.Runtime.CompactMetadataRecordDecode
import Std.Tactic.BVDecide

namespace ParserProofs.Tests.CompactMetadataRecord

open ParserProofs.CompactMetadataRecord

private theorem low32_pack (low high : UInt32) : low32 (pack low high) = low := by
  unfold pack low32
  rw [UInt32.eq_iff_toBitVec_eq]
  simp only [UInt64.toBitVec_toUInt32, UInt64.toBitVec_or, UInt64.toBitVec_shiftLeft,
    UInt32.toBitVec_toUInt64]
  bv_decide

private theorem high32_pack (low high : UInt32) : high32 (pack low high) = high := by
  unfold pack high32
  rw [UInt32.eq_iff_toBitVec_eq]
  simp only [UInt64.toBitVec_toUInt32, UInt64.toBitVec_or, UInt64.toBitVec_shiftLeft,
    UInt64.toBitVec_shiftRight, UInt32.toBitVec_toUInt64]
  bv_decide

private def byte (word index : UInt64) : UInt64 := (word >>> (index * 8)) &&& 255

theorem littleEndianWord (value : UInt64) :
    value =
      byte value 0 ||| (byte value 1 <<< 8) |||
      (byte value 2 <<< 16) ||| (byte value 3 <<< 24) |||
      (byte value 4 <<< 32) ||| (byte value 5 <<< 40) |||
      (byte value 6 <<< 48) ||| (byte value 7 <<< 56) := by
  unfold byte
  bv_decide

private def wordAt (wire : WireRecord) (offset : Nat) : UInt64 :=
  wire.words.getD (offset / 8) 0

private def scalarAt (wire : WireRecord) (offset : Nat) : UInt32 :=
  if offset % 8 = 0 then low32 (wordAt wire offset) else high32 (wordAt wire offset)

theorem wireSize (wire : WireRecord) : wire.words.length * 8 = entrySize ∧ entrySize = 80 := by
  exact ⟨rfl, rfl⟩

theorem fieldOffsets (record : Runtime.CompactMetadataRecordEncode.Input) :
    let wire := Runtime.CompactMetadataRecordEncode.run record
    wordAt wire 0 = record.offset ∧ wordAt wire 8 = record.length ∧
    scalarAt wire 16 = record.arity ∧
    scalarAt wire 20 = (record.flags ||| setterBits record.setterVisibility) ∧
    scalarAt wire 24 = kindToWire record.kind ∧
    scalarAt wire 28 = visibilityToWire record.visibility ∧
    scalarAt wire 32 = record.fqName ∧ scalarAt wire 36 = record.mangledName ∧
    scalarAt wire 40 = optionalToWire record.receiverOwner ∧
    scalarAt wire 44 = optionalToWire record.defaultStub ∧
    scalarAt wire 48 = optionalToWire record.externalName ∧
    scalarAt wire 52 = optionalToWire record.receiverType ∧
    scalarAt wire 56 = optionalToWire record.getter ∧
    scalarAt wire 60 = optionalToWire record.typeParameters ∧
    scalarAt wire 64 = optionalToWire record.companion ∧
    scalarAt wire 68 = optionalToWire record.objectInit ∧
    scalarAt wire 72 = optionalToWire record.companionInit ∧
    scalarAt wire 76 = optionalToWire record.enumInit := by
  simp [wordAt, scalarAt, List.getD, WireRecord.words, Runtime.CompactMetadataRecordEncode.run, low32_pack, high32_pack]

theorem kindRoundTrip : ∀ tag : Fin 16, kindFromWire (kindToWire tag.val.toUInt32) = some tag.val := by
  decide

theorem visibilityRoundTrip :
    ∀ tag : Fin 4, visibilityFromWire (visibilityToWire tag.val.toUInt32) = some tag.val := by
  decide

theorem absentRoundTrip : optionalToWire absent = 0 ∧ optionalFromWire 0 = absent := by
  decide

theorem presentRoundTrip (id : UInt32) (present : id ≠ 0) :
    optionalFromWire (optionalToWire id.toUInt64) = id.toUInt64 := by
  have fits : id.toUInt64 ≠ absent := by
    intro max
    have equal := congrArg UInt64.toNat max
    change id.toNat = 18446744073709551615 at equal
    have bound := id.toNat_lt
    omega
  simp [optionalFromWire, optionalToWire, fits, present]

theorem rejectsUnknownKind (input : Runtime.CompactMetadataRecordDecode.Input) (unknown : 16 ≤ low32 input.word3) :
    Runtime.CompactMetadataRecordDecode.decode input = none := by
  have missing : kindFromWire (low32 input.word3) = none := by
    rw [kindFromWire, List.idxOf?_eq_none_iff]
    simp only [kindCodes, List.mem_cons, List.not_mem_nil, or_false]
    intro equal
    rcases equal with h | h | h | h | h | h | h | h | h | h | h | h | h | h | h | h <;>
      simp [h] at unknown
  simp [Runtime.CompactMetadataRecordDecode.decode, missing]

theorem rejectsUnknownVisibility (input : Runtime.CompactMetadataRecordDecode.Input) (unknown : 4 ≤ high32 input.word3) :
    Runtime.CompactMetadataRecordDecode.decode input = none := by
  have missing : visibilityFromWire (high32 input.word3) = none := by
    rw [visibilityFromWire, List.idxOf?_eq_none_iff]
    simp only [visibilityCodes, List.mem_cons, List.not_mem_nil, or_false]
    intro equal
    rcases equal with h | h | h | h <;> simp [h] at unknown
  cases kindFromWire (low32 input.word3) <;> simp [Runtime.CompactMetadataRecordDecode.decode, *, missing]

theorem recordEnd (offset length bodySize : UInt64) :
    bodyRangeValid offset length bodySize = true ↔
      offset.toNat ≤ bodySize.toNat ∧ 0 < length.toNat ∧ length.toNat ≤ bodySize.toNat - offset.toNat := by
  simp only [bodyRangeValid, Bool.and_eq_true, bne_iff_ne, decide_eq_true_eq, endOffset]
  simp only [ne_eq, ← UInt64.toNat_inj, UInt64.toNat_zero]
  omega

theorem tableEnd (input : ParserProofs.CompactMetadataIndex.Input)
    (result : ParserProofs.CompactMetadataIndex.ScanSuccess)
    (success : ParserProofs.CompactMetadataIndex.scan input = some result) :
    result.bodyStart = result.tableStart + result.recordCount * 80 :=
  (ParserProofs.CompactMetadataIndex.scan_success_properties input result success).1.symm

end ParserProofs.Tests.CompactMetadataRecord
