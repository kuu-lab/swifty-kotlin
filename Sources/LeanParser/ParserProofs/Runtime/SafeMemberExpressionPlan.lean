import ParserProofs.SafeMemberExpressionPlan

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

-- @describe scalar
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
