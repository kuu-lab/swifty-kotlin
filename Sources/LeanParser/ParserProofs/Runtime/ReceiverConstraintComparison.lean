import ParserProofs.ReceiverConstraintFeasibility

namespace ParserProofs.Runtime.ReceiverConstraintComparison

structure DecisionInput where
  unresolvedBound : UInt8
  actualHead : UInt64
  targetHead : UInt64

structure DecisionResult where
  comparison : UInt8

private def decodeHead (word : UInt64) : Option UInt32 :=
  if word.toNat < 2^32 then some word.toUInt32 else none

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match ReceiverConstraintFeasibility.comparison
    (input.unresolvedBound != 0) (decodeHead input.actualHead) (decodeHead input.targetHead) with
  | .accept => ⟨0⟩
  | .nominal => ⟨1⟩
  | .structural => ⟨2⟩

end ParserProofs.Runtime.ReceiverConstraintComparison
