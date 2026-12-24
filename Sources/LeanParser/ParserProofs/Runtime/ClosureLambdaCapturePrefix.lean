/-
Word-ABI scan wrapper for ordinary lambda closure-capture eligibility.
-/
import ParserProofs.LambdaConversionPlans

namespace ParserProofs.Runtime.ClosureLambdaCapturePrefix

structure Input where
  words : Array UInt64

structure Result where
  captureCounts : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨(ParserProofs.ClosureLambdaCapturePrefix.plan input.words).getD #[]⟩

end ParserProofs.Runtime.ClosureLambdaCapturePrefix
