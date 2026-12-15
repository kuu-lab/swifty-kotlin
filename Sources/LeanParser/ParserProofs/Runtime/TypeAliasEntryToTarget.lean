import ParserProofs.TypeAliasToDisplay

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.TypeAliasEntry

structure Input where
  visited : Array UInt64
  symbol : UInt64
  depth : UInt32
  limit : UInt32

structure Result where
  decision : UInt8

-- @describe word ParserProofs.Runtime.TypeAliasEntry.run
def run (input : Input) : Result :=
  match TypeAliasExpansion.enter input.symbol input.visited input.depth.toNat input.limit.toNat with
  | .substitute => ⟨0⟩
  | .cycle => ⟨1⟩
  | .depthLimit => ⟨2⟩

end ParserProofs.Runtime.TypeAliasEntry
end

section
namespace ParserProofs.Runtime.TypeAliasTarget

structure Input where
  isAlias : UInt8
  isExpect : UInt8
  actualKind : UInt8
  nullable : UInt8

structure Result where
  route : UInt8
  makeNullable : UInt8

private def decodeActualKind (tag : UInt8) : TypeAliasExpansion.ActualKind :=
  match tag with
  | 1 => .classType
  | 2 => .alias
  | _ => .absent

-- @describe scalar ParserProofs.Runtime.TypeAliasTarget.run
def run (input : Input) : Result :=
  match TypeAliasExpansion.target (input.isAlias != 0) (input.isExpect != 0)
      (decodeActualKind input.actualKind) (input.nullable != 0) with
  | .keep => ⟨0, 0⟩
  | .followAlias nullable => ⟨1, if nullable then 1 else 0⟩
  | .useActualClass => ⟨2, 0⟩
  | .followActualAlias nullable => ⟨3, if nullable then 1 else 0⟩

end ParserProofs.Runtime.TypeAliasTarget
end
