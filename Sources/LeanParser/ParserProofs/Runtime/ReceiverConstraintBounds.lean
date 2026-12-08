import ParserProofs.ReceiverConstraintFeasibility

namespace ParserProofs.Runtime.ReceiverConstraintBounds

structure MergeInput where
  bounds : Array UInt64
  signatureCount : Nat

structure MergeResult where
  bounds : Array UInt64

-- @describe word
def run (input : MergeInput) : MergeResult :=
  let bounds := input.bounds.toList
  ⟨(ReceiverConstraintFeasibility.mergeBounds
    (bounds.take input.signatureCount) (bounds.drop input.signatureCount)).toArray⟩

end ParserProofs.Runtime.ReceiverConstraintBounds
