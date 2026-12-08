import ParserProofs.SequenceAccumulationRewritePlan

namespace ParserProofs.Runtime.SequenceAccumulationRewritePlan

structure ScalarInput where
  operationCode : UInt8
  isTrackedRuntimeSequence : UInt8
  argumentCount : UInt8

structure ScalarResult where
  action : UInt8
  closureEnvironment : UInt8

private def operationTag : ParserProofs.SequenceAccumulationRewritePlan.Operation → UInt8
  | .reduceIndexed => 1
  | .reduceIndexedOrNull => 2

private def environmentTag : ParserProofs.SequenceAccumulationRewritePlan.ClosureEnvironment → UInt8
  | .synthesizeZero => 0
  | .forwardArgument => 1

-- @describe scalar
def run (input : ScalarInput) : ScalarResult :=
  match ParserProofs.SequenceAccumulationRewritePlan.select
    (input.isTrackedRuntimeSequence != 0) input.operationCode input.argumentCount.toNat with
  | none => ⟨0, 0⟩
  | some plan => ⟨operationTag plan.operation, environmentTag plan.closureEnvironment⟩

end ParserProofs.Runtime.SequenceAccumulationRewritePlan
