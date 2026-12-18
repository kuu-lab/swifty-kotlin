set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.KlibChunkInt32

structure Input where
  byteCount : UInt64
  offsetBits : UInt64
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8

structure Result where
  valid : Bool
  bits : UInt32

-- @describe word ParserProofs.Runtime.KlibChunkInt32.run
def run (input : Input) : Result :=
  let offset := input.offsetBits.toInt64.toInt
  if 0 ≤ offset ∧ offset + 4 ≤ (input.byteCount.toNat : Int) then
    ⟨true, (input.first.toUInt32 <<< 24) ||| (input.second.toUInt32 <<< 16) |||
      (input.third.toUInt32 <<< 8) ||| input.fourth.toUInt32⟩
  else
    ⟨false, 0⟩

end ParserProofs.Runtime.KlibChunkInt32
end

section
namespace ParserProofs.Runtime.KlibIdSignatureScalars

structure Input where
  hasFixedMemberId : Bool
  fixedMemberId : UInt64
  hasVarintMemberId : Bool
  varintMemberId : UInt64
  hasFlags : Bool
  flags : UInt64

structure Result where
  hasMemberId : Bool
  memberId : UInt64
  flags : UInt64

-- @describe word ParserProofs.Runtime.KlibIdSignatureScalars.run
def run (input : Input) : Result :=
  let (present, memberId) :=
    if input.hasFixedMemberId then (true, input.fixedMemberId)
    else if input.hasVarintMemberId then (true, input.varintMemberId)
    else (false, 0)
  ⟨present, memberId, if input.hasFlags then input.flags else 0⟩

theorem fixed_member_id_takes_precedence (input : Input) (present : input.hasFixedMemberId = true) :
    (run input).hasMemberId = true ∧ (run input).memberId = input.fixedMemberId := by
  simp [run, present]

theorem missing_fields_use_defaults (input : Input) (fixed : input.hasFixedMemberId = false)
    (varint : input.hasVarintMemberId = false) (flags : input.hasFlags = false) :
    (run input).hasMemberId = false ∧ (run input).flags = 0 := by
  simp [run, fixed, varint, flags]

end ParserProofs.Runtime.KlibIdSignatureScalars
end

section
namespace ParserProofs.Runtime.KlibIdSignatureVariant

structure Input where
  commonWire : UInt8
  fileLocalWire : UInt8
  accessorWire : UInt8
  scopedLocalWire : UInt8
  compositeWire : UInt8
  localWire : UInt8
  fileWire : UInt8

structure Result where
  field : UInt8

-- @describe scalar ParserProofs.Runtime.KlibIdSignatureVariant.run
def run (input : Input) : Result :=
  ⟨if input.commonWire == 2 then 1
   else if input.fileLocalWire == 2 then 2
   else if input.accessorWire == 2 then 3
   else if input.scopedLocalWire == 0 then 4
   else if input.compositeWire == 2 then 5
   else if input.localWire == 2 then 6
   else if input.fileWire != 255 then 7
   else 0⟩

theorem common_precedes_other_variants (input : Input) (wire : input.commonWire = 2) :
    (run input).field = 1 := by simp [run, wire]

theorem file_accepts_any_present_wire (input : Input)
    (common : input.commonWire ≠ 2) (fileLocal : input.fileLocalWire ≠ 2)
    (accessor : input.accessorWire ≠ 2) (scopedLocal : input.scopedLocalWire ≠ 0)
    (composite : input.compositeWire ≠ 2) (localWire : input.localWire ≠ 2)
    (file : input.fileWire ≠ 255) : (run input).field = 7 := by
  simp [run, common, fileLocal, accessor, scopedLocal, composite, localWire, file]

end ParserProofs.Runtime.KlibIdSignatureVariant
end
