import ParserProofs.TailrecJoinPruning
import ParserProofs.Runtime.FrontendControlFlowRuntime

set_option warningAsError true

namespace ParserProofs.Runtime.TailrecJoinPruning

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  indices : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let count := (input.words.getD 0 0).toNat
  if input.words.size != 1 + 2 * count then ⟨0, #[]⟩ else
  let instructions := (Array.range count).map (ControlFlowBlocks.instructionAt input.words)
  ⟨1, (ParserProofs.TailrecJoinPruning.retainedIndices instructions).map UInt64.ofNat⟩

end ParserProofs.Runtime.TailrecJoinPruning
