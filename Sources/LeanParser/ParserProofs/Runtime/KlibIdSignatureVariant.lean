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

-- @describe scalar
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
