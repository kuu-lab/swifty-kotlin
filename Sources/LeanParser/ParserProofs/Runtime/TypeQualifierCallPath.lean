import ParserProofs.QualifiedTypePathPlanning

namespace ParserProofs.Runtime.TypeQualifierCallPath

open ParserProofs.TypeQualifierCallPath

structure PathInput where
  steps : Array UInt64

structure PathResult where
  accepted : Bool
  isQualified : Bool
  segmentStarts : Array UInt64

private def decodeStep (word : UInt64) : Option Step :=
  let hasTypeArguments := word &&& 4 != 0
  let hasValueArguments := word &&& 8 != 0
  let marked := word &&& 16 != 0
  match word &&& 3 with
  | 0 => some .name
  | 1 => some (.member hasTypeArguments hasValueArguments marked)
  | 2 => some (.call hasTypeArguments hasValueArguments marked)
  | _ => none

-- @describe word
def run (input : PathInput) : PathResult :=
  match input.steps.toList.mapM decodeStep >>= plan with
  | none => ⟨false, false, #[]⟩
  | some result => ⟨true, result.isQualified, result.segmentStarts.map Nat.toUInt64⟩

end ParserProofs.Runtime.TypeQualifierCallPath
