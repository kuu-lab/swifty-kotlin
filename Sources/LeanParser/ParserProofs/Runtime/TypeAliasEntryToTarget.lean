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
  isAlias : Bool
  isExpect : Bool
  actualKind : TypeAliasExpansion.ActualKind
  nullable : Bool

structure Result where
  route : UInt8
  makeNullable : Bool

-- @describe scalar ParserProofs.Runtime.TypeAliasTarget.run
def run (input : Input) : Result :=
  match TypeAliasExpansion.target input.isAlias input.isExpect input.actualKind input.nullable with
  | .keep => ⟨0, false⟩
  | .followAlias nullable => ⟨1, nullable⟩
  | .useActualClass => ⟨2, false⟩
  | .followActualAlias nullable => ⟨3, nullable⟩

end ParserProofs.Runtime.TypeAliasTarget
end
