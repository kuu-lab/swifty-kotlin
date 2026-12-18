import ParserProofs.SubstituteNullability

namespace ParserProofs.Runtime.SubstituteNullability

structure SubstScalarInput where
  hasCapture : Bool
  hasEntry : Bool
  nullability : ParserProofs.ParamNullability
  concreteNullable : Bool

structure SubstScalarResult where
  outcome : ParserProofs.SubstOutcome

-- @describe scalar
def run (input : SubstScalarInput) : SubstScalarResult :=
  ⟨ParserProofs.substituteDecision
    input.hasCapture input.hasEntry input.nullability input.concreteNullable⟩

end ParserProofs.Runtime.SubstituteNullability
