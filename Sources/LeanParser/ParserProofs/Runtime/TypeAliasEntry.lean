import ParserProofs.TypeAliasExpansion

namespace ParserProofs.Runtime.TypeAliasEntry

structure Input where
  visited : Array UInt64
  symbol : UInt64
  depth : UInt32
  limit : UInt32

structure Result where
  decision : UInt8

-- @describe word
def run (input : Input) : Result :=
  match TypeAliasExpansion.enter input.symbol input.visited input.depth.toNat input.limit.toNat with
  | .substitute => ⟨0⟩
  | .cycle => ⟨1⟩
  | .depthLimit => ⟨2⟩

end ParserProofs.Runtime.TypeAliasEntry
