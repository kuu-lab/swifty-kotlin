import ParserProofs.BoxingDecision

namespace ParserProofs.Runtime.BoxingDecision

structure Verdict where
  unbox : Bool
  boxForCopy : Bool

-- @describe word
def run (input : ParserProofs.BoxInput) : Verdict :=
  ⟨ParserProofs.needsUnboxing input, ParserProofs.needsBoxingForCopy input⟩

end ParserProofs.Runtime.BoxingDecision
