/-
Record-shaped safe member call strategy for the generated scalar binding.
-/
import ParserProofs.SafeMemberLoweringPlans

namespace ParserProofs.Runtime.SafeMemberCall

structure StrategyInput where
  lateinitForm : Bool
  scopeFunction : Bool
  noArgs : Bool
  constCallee : Bool
  receiverNonNullable : Bool

structure StrategyResult where
  strategy : ParserProofs.SafeCallStrategy

-- @describe scalar
def run (input : StrategyInput) : StrategyResult :=
  ⟨ParserProofs.selectStrategy
      input.lateinitForm input.scopeFunction input.noArgs
      input.constCallee input.receiverNonNullable⟩

end ParserProofs.Runtime.SafeMemberCall
