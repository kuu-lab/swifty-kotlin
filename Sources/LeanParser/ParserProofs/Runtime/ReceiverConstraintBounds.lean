import SemaProofs.TypeConstraintBoundPlans

namespace ParserProofs.Runtime.ReceiverConstraintBounds

structure MergeInput where
  bounds : Array UInt64
  signatureCount : Nat

structure MergeResult where
  bounds : Array UInt64

-- @describe word
def run (input : MergeInput) : MergeResult :=
  let signature := input.bounds.extract 0 input.signatureCount
  let symbol := input.bounds.extract input.signatureCount input.bounds.size
  ⟨ParserProofs.ReceiverConstraintFeasibility.mergeBoundsArray signature symbol⟩

end ParserProofs.Runtime.ReceiverConstraintBounds
