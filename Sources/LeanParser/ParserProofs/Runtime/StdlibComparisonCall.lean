import ParserProofs.StdlibComparisonLowering

namespace ParserProofs.Runtime.StdlibComparisonCall

open ParserProofs.StdlibComparisonCall

structure Input where
  shadowed : Bool
  hasStdlibCandidate : Bool
  hasOtherTopLevelCandidate : Bool
  operation : Option Operation
  numericType : Option NumericType
  arity : UInt64

structure Result where
  kind : Option Kind

-- @describe scalar
def run (input : Input) : Result :=
  ⟨classify input.shadowed input.hasStdlibCandidate input.hasOtherTopLevelCandidate
    input.operation input.numericType input.arity.toNat⟩

end ParserProofs.Runtime.StdlibComparisonCall
