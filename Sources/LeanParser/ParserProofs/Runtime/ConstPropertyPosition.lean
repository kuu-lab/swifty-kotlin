import ParserProofs.ConstPropertyValidation

namespace ParserProofs.Runtime.ConstPropertyPosition

open ParserProofs.ConstPropertyValidation

structure Input where
  site : UInt8
  isVar : UInt8

structure Result where
  invalidPosition : UInt8
  mutableProperty : UInt8

private def decodeSite : UInt8 → OwnerSite
  | 0 => .file
  | 1 => .function
  | 2 => .object
  | 3 => .companion
  | _ => .otherNominal

-- @describe scalar
def run (input : Input) : Result :=
  ⟨(invalidPosition (decodeSite input.site)).toUInt8, (input.isVar != 0).toUInt8⟩

end ParserProofs.Runtime.ConstPropertyPosition
