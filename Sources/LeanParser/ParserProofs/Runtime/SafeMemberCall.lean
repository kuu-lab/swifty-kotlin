/-
Record-shaped safe member call strategy for the generated scalar binding.
-/
import ParserProofs.SafeMemberCall

namespace ParserProofs.Runtime.SafeMemberCall

structure StrategyInput where
  lateinitForm : UInt8
  scopeFunction : UInt8
  noArgs : UInt8
  constCallee : UInt8
  receiverNonNullable : UInt8

structure StrategyResult where
  tag : UInt8

-- @describe scalar
def run (input : StrategyInput) : StrategyResult :=
  match ParserProofs.selectStrategy
      (input.lateinitForm != 0) (input.scopeFunction != 0) (input.noArgs != 0)
      (input.constCallee != 0) (input.receiverNonNullable != 0) with
  | .lateinitIsInitialized => ⟨0⟩
  | .scopeFunction => ⟨1⟩
  | .constFold => ⟨2⟩
  | .defaultDispatch => ⟨3⟩

end ParserProofs.Runtime.SafeMemberCall
