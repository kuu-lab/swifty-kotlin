/-
Record-shaped safe member call strategy for the generated scalar binding.
-/
import ParserProofs.JVMMemberCallRoutingPlans

namespace ParserProofs.Runtime.SafeMemberCall

structure StrategyInput where
  lateinitForm : Bool
  scopeFunction : Bool
  noArgs : Bool
  constCallee : Bool
  receiverNonNullable : Bool

structure StrategyResult where
  strategy : ParserProofs.SafeCallStrategy

-- @describe scalar ParserProofs.Runtime.SafeMemberCall.run
def run (input : StrategyInput) : StrategyResult :=
  ⟨ParserProofs.selectStrategy
      input.lateinitForm input.scopeFunction input.noArgs
      input.constCallee input.receiverNonNullable⟩

end ParserProofs.Runtime.SafeMemberCall

namespace ParserProofs.Runtime.SafeMemberExpressionPlan

structure Input where
  receiverIsPrimitive : Bool
  receiverIsBoxedPrimitive : Bool
  resultIsVoidUnit : Bool
  resultIsUnitReference : Bool
  discarded : Bool
  branchCompletesNormally : Bool

structure Result where
  usesSafeDispatch : Bool
  restoresPrimitiveReceiver : Bool
  allocatesResultSlot : Bool
  materializesNull : Bool
  materializesUnitFallback : Bool

-- @describe scalar ParserProofs.Runtime.SafeMemberExpressionPlan.run
def run (input : Input) : Result :=
  let plan := ParserProofs.safeMemberExpressionPlan {
    receiverIsPrimitive := input.receiverIsPrimitive
    receiverIsBoxedPrimitive := input.receiverIsBoxedPrimitive
    resultIsVoidUnit := input.resultIsVoidUnit
    resultIsUnitReference := input.resultIsUnitReference
    discarded := input.discarded
    branchCompletesNormally := input.branchCompletesNormally
  }
  {
    usesSafeDispatch := plan.usesSafeDispatch
    restoresPrimitiveReceiver := plan.restoresPrimitiveReceiver
    allocatesResultSlot := plan.allocatesResultSlot
    materializesNull := plan.materializesNull
    materializesUnitFallback := plan.materializesUnitFallback
  }

end ParserProofs.Runtime.SafeMemberExpressionPlan
