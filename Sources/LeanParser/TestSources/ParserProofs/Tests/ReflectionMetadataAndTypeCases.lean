import ParserProofs.ReflectionMetadata
import ParserProofs.ReflectionTypePlanning
import ParserProofs.Runtime.CompactMetadataWireRuntime
import ParserProofs.Runtime.DescriptionTransport
import ParserProofs.Runtime.ReflectionMetadataRuntime
import ParserProofs.Runtime.TypeDisplay
import ParserProofs.Runtime.TypeSignatureEncodingFFI
import ParserProofs.TypeSignatureEncoding
import Std.Tactic.BVDecide

section

section

/-! ## Kotlin metadata D1 byte transport -/

namespace ParserProofs.Tests.KotlinMetadataD1Wire

open ParserProofs.Runtime.KotlinMetadataD1Decode
open ParserProofs.Runtime.DescriptionTransport (pushU64LE)

private def frame (units : List Nat) : ByteArray :=
  units.foldl pushU64LE (pushU64LE ByteArray.empty units.length)
private def direct := frame [0, 65, 0x20AC, 0xD83D]

#guard (run ⟨direct⟩).words == #[3, 0x3DAC41]
#guard (run ⟨direct ++ ByteArray.mk #[0xFF]⟩).words == #[3, 0x3DAC41]
#guard (run ⟨direct.extract 0 (direct.size - 1)⟩).words == #[0]
#guard (run ⟨frame [0xFFFF, 2, 2, 2, 2, 2, 2, 2, 2]⟩).words == #[7, 0x02040810204081]
#guard (run ⟨frame [] ++ ByteArray.mk #[0xAA]⟩).words == #[0]
#guard (run ⟨pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF⟩).words == #[0]
#guard (run ⟨ByteArray.mk #[1,2,3,4,5,6,7]⟩).words == #[0]

end ParserProofs.Tests.KotlinMetadataD1Wire

end

/- Original test module: ReflectionCalleeAndTypeCases. -/

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.ExternalCalleeNames.Tests

#guard effectiveEntryKey 42 99 .stringLength 1 == 99
#guard effectiveEntryKey 42 99 .stringLength 2 == 42
#guard effectiveEntryKey 42 99 .ordinary 1 == 42
#guard primitiveAlias .bitwiseAnd true == .none
#guard primitiveAlias .bitwiseAnd false == .bitwiseAnd
#guard primitiveAlias .doubleRoundToInt true == .doubleRoundToInt
#guard primitiveAlias .ordinary false == .none
#guard encodePrimitiveAlias (primitiveAlias .assertLazy false) == 9

end ParserProofs.ExternalCalleeNames.Tests
end

section
namespace ParserProofs.Tests.ExternalPhysicalSignature

open ParserProofs.ExternalPhysicalSignature

def sampleInput : SignatureInput := {
  parameters := [
    { logicalStringAggregate := true, isVararg := false, abiKind := .handle },
    { logicalStringAggregate := false, isVararg := true, abiKind := .other },
    { logicalStringAggregate := true, isVararg := false, abiKind := .other }
  ],
  hasRuntimeSpec := true,
  abiParameterCountMatches := true,
  isRawNumericComparisonHelper := false,
  appendThrownChannel := true,
  returnConversionLogicalStringAggregate := true,
  returnFallbackLogicalStringAggregate := true,
  returnABIKind := .handle
}

example : physicalParameters sampleInput = [.word, .word, .stringAggregate, .outPointer] := rfl
example : physicalReturn sampleInput = .word := rfl
example : (physicalParameters sampleInput).length = sampleInput.parameters.length + 1 := rfl
example : (physicalParameters sampleInput).take sampleInput.parameters.length = [.word, .word, .stringAggregate] := rfl

end ParserProofs.Tests.ExternalPhysicalSignature
end

end

section
set_option warningAsError true

namespace ParserProofs.Tests.ExternalCalleeWordPlan

open ParserProofs.Runtime.ExternalCalleeNamesFFI

#guard (run ⟨#[]⟩).valid && (run ⟨#[]⟩).pairs.isEmpty
#guard !(run ⟨#[7]⟩).valid
#guard !(run ⟨#[7, 0, 1, 8, 0]⟩).valid
#guard (run ⟨#[7, 0, 3, 7, 0, 2, 7, 0, 5]⟩).pairs == #[7, 5]
#guard (run ⟨#[7, 1, 1, 8, 1, 1]⟩).pairs == #[0, 1]
#guard (run ⟨#[7, 1, 2]⟩).pairs == #[7, 2]
#guard (run ⟨#[7, 18446744073709551615, 1]⟩).pairs == #[7, 1]
#guard (run ⟨#[18446744073709551615, 0, 18446744073709551615]⟩).pairs ==
  #[18446744073709551615, 18446744073709551615]

end ParserProofs.Tests.ExternalCalleeWordPlan

end

section

/-! ## LocalKClassCastName -/

namespace ParserProofs.Tests.LocalKClassCastName

open ParserProofs.LocalKClassCastName

private def target : Declaration := ⟨30, -1, ⟨1, 8, 10⟩, false, true⟩

private def owner (id start finish : Int) (file : Int := 1) (parent : Int := -1) : Declaration :=
  ⟨id, parent, ⟨file, start, finish⟩, true, false⟩

private def sibling (id start finish : Int) (file : Int := 1) : Declaration :=
  ⟨id, -1, ⟨file, start, finish⟩, false, true⟩

example : plan target [owner 1 0 25, owner 5 3 20, owner 4 3 20, owner 2 8 10 2,
    owner 3 8 10 1 30, target] = some (4, 1) := by decide

example : plan target [owner 4 3 20, owner 5 3 20] = some (4, 1) := by decide

example : plan target [owner 4 3 20, sibling 10 3 8, sibling 11 8 9, sibling 12 9 10,
    sibling 13 3 8 2, sibling 14 1 6, sibling 15 4 21, target] = some (4, 2) := by decide

example : plan target [owner 4 3 20 2] = none := by decide

example : plan { target with anonymous := false } [owner 4 3 20, sibling 10 3 8]
    = some (4, 0) := by decide

example : render ["sample", "外側", "inner"] "地元" 0 = some "sample.外側.inner$地元" := by decide

example : render ["owner"] "anonymous" 12 = some "owner$12" := by decide

example : render [""] "Local" 0 = none := by decide

end ParserProofs.Tests.LocalKClassCastName

end

end

section

/- Original test module: ReflectionMetadataCases. -/

section

/- Original module: CompactMetadataRecord. -/

namespace ParserProofs.Tests.CompactMetadataRecord

open ParserProofs.CompactMetadataRecord

private def compactStringWords (bytes : Array UInt8) (count : UInt64) : Array UInt64 :=
  (Runtime.CompactMetadataStrings.run ⟨ByteArray.mk bytes, count⟩).words

-- Preserve the existing table header and nil-field index, without a second length word.
#guard compactStringWords #[] 0 == #[1, 4, 0]
#guard compactStringWords #[0] 1 == #[1, 4, 0, 0]
-- Partial final word is little-endian and zero padded; exact word boundaries do not pad again.
#guard compactStringWords #[1, 1, 0, 0, 0, 97] 1 == #[2, 9, 1, 0x100000000, 97]
#guard compactStringWords #[1, 8, 0, 0, 0, 97, 98, 99, 100, 101, 102, 103, 104] 1 ==
  #[2, 16, 1, 0x800000000, 0x6867666564636261]
-- Canonical duplicate key reuses first spelling and index.
#guard compactStringWords #[1, 1, 0, 0, 0, 97, 2, 1, 0, 0, 0, 120, 1, 0, 0, 0, 97] 2 ==
  #[2, 9, 1, 1, 0x100000000, 97]
#guard compactStringWords #[3] 1 == #[]
#guard compactStringWords #[1, 1, 0, 0, 0] 1 == #[]
#guard compactStringWords #[0, 0] 1 == #[]
#guard compactStringWords #[1, 1, 0, 0, 0, 255] 1 == #[]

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
  cases kindFromWire (low32 input.word3) <;> simp [Runtime.CompactMetadataRecordDecode.decode, *]

theorem recordEnd (offset length bodySize : UInt64) :
    bodyRangeValid offset length bodySize = true ↔
      offset.toNat ≤ bodySize.toNat ∧ 0 < length.toNat ∧ length.toNat ≤ bodySize.toNat - offset.toNat := by
  simp only [bodyRangeValid, Bool.and_eq_true, bne_iff_ne, decide_eq_true_eq]
  simp only [endOffset, ne_eq, ← UInt64.toNat_inj, UInt64.toNat_zero]
  omega

theorem tableEnd (input : ParserProofs.CompactMetadataIndex.Input)
    (result : ParserProofs.CompactMetadataIndex.ScanSuccess)
    (success : ParserProofs.CompactMetadataIndex.scan input = some result) :
    result.bodyStart = result.tableStart + result.recordCount * 80 :=
  (ParserProofs.CompactMetadataIndex.scan_success_properties input result success).1.symm

private def indexHeader (strings payload : UInt64) : Array UInt64 :=
  #[107, 107, 108, 105, 98, 45, 109, 101, 116, 97, 100, 97, 116, 97, 45, 118, 51, 10,
    0, 0, 0, 0, strings, 0, 0, 0, payload, 0, 0, 0, 80, 0, 0, 0]

#guard (Runtime.CompactMetadataIndex.run ⟨indexHeader 1 4 ++ #[0, 0, 0, 0]⟩).stringRanges == #[38, 38]
#guard (Runtime.CompactMetadataIndex.run
  ⟨indexHeader 3 15 ++ #[2, 0, 0, 0, 255, 128, 0, 0, 0, 0, 1, 0, 0, 0, 42]⟩).stringRanges ==
    #[38, 40, 44, 44, 48, 49]
#guard (Runtime.CompactMetadataIndex.run ⟨indexHeader 1 4 ++ #[1, 0, 0, 0]⟩).valid == 0
#guard (Runtime.CompactMetadataIndex.run ⟨indexHeader 0 0⟩).stringRanges == #[]

end ParserProofs.Tests.CompactMetadataRecord

end

section

/-! ## Type signature unprefixed packing -/

namespace ParserProofs.Tests.TypeSignaturePacking

open ParserProofs.Runtime.TypeSignatureEncode

private def encodedName (name : String) : Array UInt64 :=
  #[0,6,0,0,1,name.utf8ByteSize.toUInt64] ++ name.toUTF8.data.map (·.toUInt64)

private def exactWord := run ⟨encodedName "abcdef"⟩
private def partialWord := run ⟨encodedName "abcdefg"⟩
private def unicode := run ⟨encodedName "日本語"⟩
private def malformed := run ⟨#[0,6,0,0,1,1,256]⟩

#guard exactWord.valid && exactWord.byteCount == 8 && exactWord.packedBytes == #[0x3B6665646362614C]
#guard partialWord.valid && partialWord.byteCount == 9 && partialWord.packedBytes == #[0x676665646362614C, 0x3B]
#guard unicode.valid && unicode.byteCount == 11 && unicode.packedBytes == #[0xE8AC9CE6A597E64C, 0x3B9EAA]
#guard !malformed.valid && malformed.byteCount == 0 && malformed.packedBytes.isEmpty
#guard !(run ⟨#[0,6,0,0,1,1,255]⟩).valid
#guard !(run ⟨#[]⟩).valid

end ParserProofs.Tests.TypeSignaturePacking

end

section

/- Original module: CompactIndexScalarCodec. -/

namespace ParserProofs.CompactIndexScalarCodec

theorem encode_byte_order (bits : UInt64) :
    let bytes := Runtime.CompactIndexScalarEncode.run ⟨bits⟩
    bytes.b0.toBitVec = bits.toBitVec.extractLsb' 0 8 ∧
    bytes.b1.toBitVec = bits.toBitVec.extractLsb' 8 8 ∧
    bytes.b2.toBitVec = bits.toBitVec.extractLsb' 16 8 ∧
    bytes.b3.toBitVec = bits.toBitVec.extractLsb' 24 8 ∧
    bytes.b4.toBitVec = bits.toBitVec.extractLsb' 32 8 ∧
    bytes.b5.toBitVec = bits.toBitVec.extractLsb' 40 8 ∧
    bytes.b6.toBitVec = bits.toBitVec.extractLsb' 48 8 ∧
    bytes.b7.toBitVec = bits.toBitVec.extractLsb' 56 8 := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;>
    (ext i; simp [Runtime.CompactIndexScalarEncode.run, encode])

theorem decode_encode (bits : UInt64) : decode (encode bits) = bits := by
  apply UInt64.eq_of_toBitVec_eq
  simp only [decode, encode, UInt64.toBitVec_or, UInt64.toBitVec_shiftLeft,
    UInt8.toBitVec_toUInt64, UInt64.toBitVec_toUInt8, UInt64.toBitVec_shiftRight]
  ext i
  simp
  grind

private def loadAt (read : Nat → UInt8) (offset width : Nat) : Bytes :=
  let byte i := if i < width then read (offset + i) else 0
  ⟨byte 0, byte 1, byte 2, byte 3, byte 4, byte 5, byte 6, byte 7⟩

theorem unaligned_load (read : Nat → UInt8) (offset : Nat) :
    let b i := (read (offset + i)).toBitVec
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 1)).bits.toBitVec = (b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 2)).bits.toBitVec =
      (b 1 ++ b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 4)).bits.toBitVec =
      (b 3 ++ b 2 ++ b 1 ++ b 0).zeroExtend 64 ∧
    (Runtime.CompactIndexScalarDecode.run (loadAt read offset 8)).bits.toBitVec =
      b 7 ++ b 6 ++ b 5 ++ b 4 ++ b 3 ++ b 2 ++ b 1 ++ b 0 := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;>
    (ext i; simp [Runtime.CompactIndexScalarDecode.run, loadAt, decode]; try grind)

theorem signed_roundtrip (width : Nat) (hwidth : width ≤ 64) (bits : BitVec width) :
    ((decode (encode (UInt64.ofBitVec (bits.zeroExtend 64)))).toBitVec.truncate width).toInt =
      bits.toInt := by
  rw [decode_encode]
  simp only [BitVec.truncate, BitVec.zeroExtend_eq_setWidth,
    BitVec.setWidth_setWidth_of_le bits hwidth, BitVec.setWidth_eq]

end ParserProofs.CompactIndexScalarCodec

end

section

/- Original module: KClassSupertypes. -/

namespace ParserProofs.Tests.KClassSupertypes

open ParserProofs.KClassSupertypes

private def anyEntry : Entry := ⟨"kotlin.Any", "kotlin.Any", "kotlin.Any", true⟩
private def parent : Entry := ⟨"example.Parent", "example.Parent", "example.Par", true⟩
private def generic : Entry :=
  ⟨"example.Generic<kotlin.String>", "example.Generic<kotlin.String>", "example.Gen", false⟩

example (kind : Kind) (simpleName : String) (entries : List Entry) :
    displayNames kind "kotlin.Any" simpleName entries = [] := rfl

example : joined .annotationClass "example.Tag" "Tag" [parent] =
    "kotlin.Annotation|kotlin.Any" := by decide

example : joined .enumClass "" "Choice" [anyEntry, generic] =
    "kotlin.Enum<Choice>|example.Generic<kotlin.String>|kotlin.Any" := by native_decide

example :
    joined .enumClass "example.Choice" "Choice"
      [generic, ⟨"kotlin.Enum<example.Choice>", "kotlin.Enum<example.Choice>", "kotlin.Enum", true⟩] =
    "example.Generic<kotlin.String>|kotlin.Enum<example.Choice>" := by native_decide

example : joined .interface "example.Child" "Child" [anyEntry, generic, generic] =
    "example.Generic<kotlin.String>|kotlin.Any" := by native_decide

example : joined .other "example.Child" "Child" [anyEntry, parent, generic] =
    "example.Parent|example.Generic<kotlin.String>" := by native_decide

example : joined .other "example.Child" "Child" [⟨"", "", "", true⟩] =
    "kotlin.Any" := by decide

example :
    displayNames .other "example.Child" "Child"
      [⟨"é", "é", "", false⟩, ⟨"é", "é", "", true⟩] = ["é", "kotlin.Any"] := by native_decide

end ParserProofs.Tests.KClassSupertypes

end

section

/- Original module: KTypeEnclosingArgumentOrder. -/

namespace ParserProofs.Tests.KTypeEnclosingArgumentOrder

open ParserProofs.KTypeEnclosingArgumentOrder

-- Edge-case pinning, mirroring the product behavior case by case.

-- Multiple generic owners reverse the storage order tile by tile:
-- `[A, B]` for `Outer<A>.Middle<B>.Inner` becomes `[B, A]`.
example : reflectionOrder [1, 1] ['a', 'b'] = ['b', 'a'] := by decide

-- Three owners reverse fully; tiles keep their internal order.
example : reflectionOrder [1, 1, 1] [1, 2, 3] = [3, 2, 1] := by decide
example : reflectionOrder [2, 1] ['a', 'b', 'c'] = ['b', 'c', 'a'] := by decide

-- A non-generic owner consumes nothing, so for
-- `Outer<A>.NonGenericMiddle.Inner` the storage `[A]` is unchanged; in a
-- longer chain the skipped owner simply drops out of the tile sequence.
example : reflectionOrder [0, 1] ['a'] = ['a'] := by decide
example : reflectionOrder [1, 0, 2] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by decide

-- An owner whose arity exceeds the remaining count is skipped exactly like a
-- non-generic owner — the case of generic ancestors beyond the inner chain.
example : reflectionOrder [5, 1] [0, 1] = [1, 0] := by decide
example : reflectionOrder [0, 1] ['a', 'b'] = reflectionOrder [5, 1] ['a', 'b'] := by decide

-- Elements never attributed to any owner keep their storage order and go
-- last, after every consumed tile.
example : reflectionOrder [1] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by decide

-- With no owners at all, or only skipped ones, the whole input is remainder
-- and the order is unchanged.
example : reflectionOrder [] ['a', 'b'] = ['a', 'b'] := by decide
example : reflectionOrder [0, 0] ['x', 'y'] = ['x', 'y'] := by decide

-- The index plan agrees with the reordering element by element.
example : indexPlan [2, 1] 3 = [1, 2, 0] := by decide
example : indexPlan [1] 3 = [2, 0, 1] := by decide

end ParserProofs.Tests.KTypeEnclosingArgumentOrder

end

section

/-! ## KClass supertypes unprefixed byte packing -/

namespace ParserProofs.Tests.KClassSupertypesPacking

open ParserProofs.Runtime.KClassSupertypesJoin
open ParserProofs.Runtime.DescriptionTransport (pushStringFrame)
open ParserProofs.GeneratedEnumCodes

private def header (qualified simple : String) :=
  pushStringFrame (pushStringFrame ByteArray.empty qualified) simple
private def entry (display : String) :=
  (pushStringFrame (pushStringFrame (pushStringFrame ByteArray.empty display) "pkg.Base") "").push 1
private def input (display : String) := run ⟨header "pkg.X" "X" ++ entry display, UInt8.ofNat symbolKindClass, 1⟩
private def empty := run ⟨header "kotlin.Any" "Any", UInt8.ofNat symbolKindClass, 0⟩
private def exactWord := input "abcdefgh"
private def partialWord := input "abcdefghi"
private def unicode := input "日本語"

#guard empty.valid && empty.byteCount == 0 && empty.packedBytes.isEmpty
#guard exactWord.valid && exactWord.byteCount == 8 && exactWord.packedBytes == #[0x6867666564636261]
#guard partialWord.valid && partialWord.byteCount == 9 && partialWord.packedBytes == #[0x6867666564636261, 0x69]
#guard unicode.valid && unicode.byteCount == 9 && unicode.packedBytes == #[0xAAE8AC9CE6A597E6, 0x9E]
#guard !(run ⟨header "pkg.X" "X" ++ entry "x" ++ ByteArray.mk #[0], UInt8.ofNat symbolKindClass, 1⟩).valid

end ParserProofs.Tests.KClassSupertypesPacking

end

section

/- Original module: TypeDisplay. -/

namespace ParserProofs.Tests.TypeDisplay

open ParserProofs.TypeDisplay
open ParserProofs.Runtime.TypeDisplay (render)

#guard functionName .reflection .nullable #["kotlin.String", "kotlin.Int"] true
    (some "kotlin.Long") #["out kotlin.String", "*"] "kotlin.Unit!" ==
  "(context(kotlin.String, kotlin.Int) suspend kotlin.Long.(out kotlin.String, *) -> kotlin.Unit!)?"

#guard functionName .diagnostic .platform #[] false none #[] "Unit" == "() -> Unit!"

#guard render #[3, 1, 0, 8, 0, 0, 0, 0,
    2, 1, 1, 6, 0, 0, 0, 0, 9, 1, 0, 0, 1, 0, 0, 0,
    10, 1, 0, 0, 0, 0, 0, 0, 4, 1, 2, 0, 3, 0, 0, 0,
    2, 1, 2, 3, 0, 0, 0, 0, 6, 1, 0, 0, 2, 0, 0, 0]
    "例.ListStringAny".toUTF8 == some "例.List<in kotlin.String?, *> & kotlin.Any"

#guard (render #[8, 1, 0, 0, 1, 0, 0, 0] "".toUTF8).isNone
#guard (render #[3, 1, 0, 4, 0, 0, 0, 0] "例".toUTF8).isNone

end ParserProofs.Tests.TypeDisplay

end

section

/-! ## Reflection metadata serialization byte packing -/

namespace ParserProofs.Tests.ReflectionMetadataSerializationWire

open ParserProofs.Runtime.ReflectionMetadataSerialization
open ParserProofs.Runtime.DescriptionTransport (pushU64LE)

private def u32 (n : Nat) : ByteArray :=
  ByteArray.mk ((List.range 4).map (fun i => UInt8.ofNat (n / 256^i))).toArray

private def emptyRecord : ByteArray :=
  pushU64LE (ByteArray.mk #[1,0,0]) 0 ++ pushU64LE (ByteArray.mk #[0,0]) 0 ++
    pushU64LE (ByteArray.mk #[0,0]) 0 ++ ByteArray.mk #[0] ++ u32 1 ++ u32 0 ++ ByteArray.mk #[65]

#guard (run ⟨ByteArray.empty, 0⟩).words == #[20, 0x14D524B4B, 0x1000000000, 0]
#guard (run ⟨emptyRecord, 1⟩).words ==
  #[49, 0x14D524B4B, 0x2800000001, 1, 0xFFFFFFFF00000000, 0xFFFFFFFFFFFFFFFF, 0x100000001, 0x41]
#guard (run ⟨emptyRecord ++ ByteArray.mk #[0], 1⟩).words == #[0]
#guard (run ⟨emptyRecord.extract 0 (emptyRecord.size - 1), 1⟩).words == #[0]
#guard (run ⟨ByteArray.empty, 1⟩).words == #[0]
#guard (run ⟨emptyRecord, 0⟩).words == #[0]

end ParserProofs.Tests.ReflectionMetadataSerializationWire

end

section

/- Original module: TypeSignatureEncoding. -/

namespace ParserProofs.Tests.TypeSignatureEncoding

open ParserProofs.TypeSignatureEncoding

example :
    functionType ["I", "Q<J>"] (some "L例.Box;") ["KC<T-12>", "X<A&N>"] "U" true true =
      "KSF2<C2<I,Q<J>>,RL例.Box;,KC<T-12>,X<A&N>,U>" := by decide

example :
    classType (namedClass ["例", "Box"]) ["I", covariant "Q<J>", contravariant "U", "*"] =
      "L例.Box<I,O<Q<J>>,N<U>,*>;" := by decide

end ParserProofs.Tests.TypeSignatureEncoding

end

end

section

/-! ## KClass supertypes byte transport -/

namespace ParserProofs.Tests.KClassSupertypesWire

open ParserProofs.Runtime.KClassSupertypesJoin
open ParserProofs.Runtime.DescriptionTransport (pushStringFrame pushU64LE packByteArray)
open ParserProofs.GeneratedEnumCodes

private def header := pushStringFrame (pushStringFrame ByteArray.empty "pkg.例") "例"
private def entry := (pushStringFrame (pushStringFrame (pushStringFrame ByteArray.empty "基底") "pkg.Base") "").push 2
private def validBytes := header ++ entry
private def result := run ⟨validBytes, UInt8.ofNat symbolKindClass, 1⟩

#guard result.valid && result.byteCount == "基底".utf8ByteSize.toUInt64 &&
  result.packedBytes == (packByteArray "基底".toUTF8).extract 1 2
#guard !(run ⟨validBytes ++ ByteArray.mk #[0], UInt8.ofNat symbolKindClass, 1⟩).valid
#guard !(run ⟨validBytes.extract 0 (validBytes.size - 1), UInt8.ofNat symbolKindClass, 1⟩).valid
#guard !(run ⟨header, UInt8.ofNat symbolKindClass, 0xFFFFFFFFFFFFFFFF⟩).valid
#guard !(run ⟨pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF, UInt8.ofNat symbolKindClass, 0⟩).valid
#guard !(run ⟨pushU64LE ByteArray.empty 1 ++ ByteArray.mk #[0xFF], UInt8.ofNat symbolKindClass, 0⟩).valid

end ParserProofs.Tests.KClassSupertypesWire

end
