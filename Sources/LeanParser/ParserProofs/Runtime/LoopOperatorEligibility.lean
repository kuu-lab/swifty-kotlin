import ParserProofs.IterationResolutionPlans

namespace ParserProofs.Runtime.LoopOperatorEligibility

structure Input where
  memberExtension : UInt8
  expectedMemberExtension : UInt8
  isOperator : UInt8
  zeroParameters : UInt8
  synthetic : UInt8
  sourceBacked : UInt8
  excludeUnbackedSynthetic : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if ParserProofs.LoopOperatorResolution.eligible
    (input.memberExtension != 0) (input.expectedMemberExtension != 0)
    (input.isOperator != 0) (input.zeroParameters != 0) (input.synthetic != 0)
    (input.sourceBacked != 0) (input.excludeUnbackedSynthetic != 0) then 1 else 0⟩

end ParserProofs.Runtime.LoopOperatorEligibility
