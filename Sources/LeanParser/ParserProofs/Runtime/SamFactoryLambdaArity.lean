import ParserProofs.SamFactoryRefinement

namespace ParserProofs.Runtime.SamFactoryLambdaArity

open ParserProofs.SamFactoryRefinement

structure ArityInput where
  lambdaParams : UInt64
  functionParams : UInt64

structure ArityResult where
  accepts : Bool

-- @describe word
def run (input : ArityInput) : ArityResult :=
  ⟨acceptsLambdaArity input.lambdaParams.toNat input.functionParams.toNat⟩

end ParserProofs.Runtime.SamFactoryLambdaArity
