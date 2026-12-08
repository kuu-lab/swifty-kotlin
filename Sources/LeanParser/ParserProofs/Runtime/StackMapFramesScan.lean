/-
Record-shaped stack map frame encoding for the generated word binding.
Input is the program counter list; output is the interleaved (pc, delta)
pairs exactly as the original ABI wrote them.
-/
import ParserProofs.StackMapFrames

namespace ParserProofs.Runtime.StackMapFramesScan

structure Input where
  pcs : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let pcs := input.pcs.toList.map UInt64.toNat
  let frames := ParserProofs.StackMapFrames.encodeFrames pcs
  ⟨(frames.flatMap fun frame => [UInt64.ofNat frame.pc, UInt64.ofNat frame.delta]).toArray⟩

end ParserProofs.Runtime.StackMapFramesScan
