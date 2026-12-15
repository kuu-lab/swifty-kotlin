import ParserProofs.TypeAliasExpansion

namespace ParserProofs.Runtime.TypeAliasEntry

structure Input where
  visited : Array UInt64
  symbol : UInt64
  depth : UInt32
  limit : UInt32

structure Result where
  decision : TypeAliasExpansion.EntryDecision

-- @describe word
def run (input : Input) : Result :=
  ⟨TypeAliasExpansion.enter input.symbol input.visited input.depth.toNat input.limit.toNat⟩

end ParserProofs.Runtime.TypeAliasEntry
