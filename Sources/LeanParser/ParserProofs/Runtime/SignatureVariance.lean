import ParserProofs.JVMGenericSignaturePlans

namespace ParserProofs.Runtime.SignatureVariance

structure SignatureVarianceInput where
  kind : ParserProofs.ArgKind
  declVariance : ParserProofs.Variance
  parameterPosition : Bool
  suppressed : Bool
  argumentFinal : Bool
  forcedWildcard : Bool

structure SignatureVarianceResult where
  sigPrefix : ParserProofs.SigPrefix

-- @describe scalar
def run (input : SignatureVarianceInput) : SignatureVarianceResult :=
  ⟨ParserProofs.variancePrefix
    input.kind
    input.declVariance
    input.parameterPosition
    input.suppressed
    input.argumentFinal
    input.forcedWildcard⟩

end ParserProofs.Runtime.SignatureVariance
