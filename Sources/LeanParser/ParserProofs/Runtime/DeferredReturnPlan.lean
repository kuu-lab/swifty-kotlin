import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.DeferredReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  parameterCount : UInt64
  argumentCount : UInt64
  hasElement : Bool

structure Result where
  action : DeferredAction

-- @describe scalar
def run (input : Input) : Result :=
  ⟨deferredAction input.parameterCount.toNat input.argumentCount.toNat input.hasElement⟩

end ParserProofs.Runtime.DeferredReturnPlan
