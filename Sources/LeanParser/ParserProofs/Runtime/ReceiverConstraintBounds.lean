import Std.Data.HashSet
import ParserProofs.ReceiverConstraintFeasibility

namespace ParserProofs.Runtime.ReceiverConstraintBounds

structure MergeInput where
  bounds : Array UInt64
  signatureCount : Nat

structure MergeResult where
  bounds : Array UInt64

-- @describe word
def run (input : MergeInput) : MergeResult := Id.run do
  let signature := input.bounds.extract 0 input.signatureCount
  let symbol := input.bounds.extract input.signatureCount input.bounds.size
  let mut signatureSet : Std.HashSet UInt64 := {}
  for bound in signature do
    signatureSet := signatureSet.insert bound
  let mut merged := #[]
  for bound in signature do
    merged := merged.push bound
  for bound in symbol do
    if !signatureSet.contains bound then
      merged := merged.push bound
  return ⟨merged⟩

end ParserProofs.Runtime.ReceiverConstraintBounds
