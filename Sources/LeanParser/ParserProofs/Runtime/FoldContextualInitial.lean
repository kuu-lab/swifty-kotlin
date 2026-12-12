import ParserProofs.FoldAccumulator

namespace ParserProofs.Runtime.FoldContextualInitial

structure Input where
  hasError : Bool
  isSubtype : Bool

structure Result where
  acceptContextual : Bool

-- @describe word
def run (input : Input) : Result :=
  ⟨ParserProofs.FoldAccumulator.acceptContextualInitial input.hasError input.isSubtype⟩

end ParserProofs.Runtime.FoldContextualInitial
