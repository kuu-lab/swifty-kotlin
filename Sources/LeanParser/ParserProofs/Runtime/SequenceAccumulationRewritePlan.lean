import ParserProofs.SequenceAccumulationRewritePlan

namespace ParserProofs.Runtime.SequenceAccumulationRewritePlan

structure ScalarInput where
  operationCode : UInt8
  isTrackedRuntimeSequence : Bool
  argumentCount : UInt8

structure ScalarResult where
  operation : Option ParserProofs.SequenceAccumulationRewritePlan.Operation
  closureEnvironment : ParserProofs.SequenceAccumulationRewritePlan.ClosureEnvironment

-- @describe scalar
def run (input : ScalarInput) : ScalarResult :=
  match ParserProofs.SequenceAccumulationRewritePlan.select
    input.isTrackedRuntimeSequence input.operationCode input.argumentCount.toNat with
  | none => ⟨none, .synthesizeZero⟩
  | some plan => ⟨some plan.operation, plan.closureEnvironment⟩

end ParserProofs.Runtime.SequenceAccumulationRewritePlan
