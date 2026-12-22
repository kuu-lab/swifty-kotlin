/-
Record-shaped LubNullability decision for the generated scalar binding.
-/
import ParserProofs.NullabilityRules

namespace ParserProofs.Runtime.LubNullability

structure DecisionInput where
  anyMarked : Bool
  anyCapable : Bool
  baseCapable : Bool

structure DecisionResult where
  decision : ParserProofs.LubWrap

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.lubWrapDecision input.anyMarked input.anyCapable input.baseCapable⟩

end ParserProofs.Runtime.LubNullability
