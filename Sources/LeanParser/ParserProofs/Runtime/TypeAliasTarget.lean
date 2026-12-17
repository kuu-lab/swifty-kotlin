import ParserProofs.TypeAliasToDisplay

namespace ParserProofs.Runtime.TypeAliasTarget

structure Input where
  isAlias : Bool
  isExpect : Bool
  actualKind : TypeAliasExpansion.ActualKind
  nullable : Bool

structure Result where
  route : UInt8
  makeNullable : Bool

-- @describe scalar
def run (input : Input) : Result :=
  match TypeAliasExpansion.target input.isAlias input.isExpect input.actualKind input.nullable with
  | .keep => ⟨0, false⟩
  | .followAlias nullable => ⟨1, nullable⟩
  | .useActualClass => ⟨2, false⟩
  | .followActualAlias nullable => ⟨3, nullable⟩

end ParserProofs.Runtime.TypeAliasTarget
