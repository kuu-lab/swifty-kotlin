/-
Record-shaped expression-start decision for the generated scalar binding.
-/
import ParserProofs.ExpressionStart

namespace ParserProofs.Runtime.ExpressionStart

open ParserProofs.ExpressionStart

structure Input where
  token : UInt8

structure Result where
  canStart : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if canStartExpression (inputFromCode input.token.toNat) then 1 else 0⟩

end ParserProofs.Runtime.ExpressionStart
