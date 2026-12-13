import ParserProofs.SafeMemberExpressionPlan

namespace ParserProofs.Runtime.SafeMemberExpressionPlan

structure Input where
  receiverIsPrimitive : UInt8
  receiverIsBoxedPrimitive : UInt8
  resultIsVoidUnit : UInt8
  resultIsUnitReference : UInt8
  discarded : UInt8
  branchCompletesNormally : UInt8

structure Result where
  usesSafeDispatch : UInt8
  restoresPrimitiveReceiver : UInt8
  allocatesResultSlot : UInt8
  materializesNull : UInt8
  materializesUnitFallback : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let plan := ParserProofs.safeMemberExpressionPlan {
    receiverIsPrimitive := input.receiverIsPrimitive != 0
    receiverIsBoxedPrimitive := input.receiverIsBoxedPrimitive != 0
    resultIsVoidUnit := input.resultIsVoidUnit != 0
    resultIsUnitReference := input.resultIsUnitReference != 0
    discarded := input.discarded != 0
    branchCompletesNormally := input.branchCompletesNormally != 0
  }
  {
    usesSafeDispatch := if plan.usesSafeDispatch then 1 else 0
    restoresPrimitiveReceiver := if plan.restoresPrimitiveReceiver then 1 else 0
    allocatesResultSlot := if plan.allocatesResultSlot then 1 else 0
    materializesNull := if plan.materializesNull then 1 else 0
    materializesUnitFallback := if plan.materializesUnitFallback then 1 else 0
  }

end ParserProofs.Runtime.SafeMemberExpressionPlan
