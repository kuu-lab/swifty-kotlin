import ParserProofs.CoroutineBuilderReturnPlan

namespace ParserProofs.Runtime.DeferredReturnPlan

open ParserProofs.CoroutineBuilderReturnPlan

structure Input where
  parameterCount : UInt64
  argumentCount : UInt64
  hasElement : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match deferredAction input.parameterCount.toNat input.argumentCount.toNat (input.hasElement == 1) with
    | .fallback => 0 | .projectElement => 1 | .projectNullableAny => 2⟩

end ParserProofs.Runtime.DeferredReturnPlan
