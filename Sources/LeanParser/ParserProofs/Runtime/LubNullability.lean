/-
Record-shaped LubNullability decision for the generated scalar binding.
-/
import ParserProofs.LubNullability

namespace ParserProofs.Runtime.LubNullability

structure DecisionInput where
  anyMarked : UInt8
  anyCapable : UInt8
  baseCapable : UInt8

structure DecisionResult where
  tag : UInt8

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match ParserProofs.lubWrapDecision (isValid input.anyMarked) (isValid input.anyCapable) (isValid input.baseCapable) with
  | .plain => ⟨0⟩
  | .wrapped => ⟨1⟩

end ParserProofs.Runtime.LubNullability
