/-
Record-shaped nested block comment scan for the generated scan binding.
-/
import ParserProofs.BlockCommentScan

namespace ParserProofs.Runtime.BlockCommentScan

open ParserProofs

structure Input where
  bytes : ByteArray

structure Result where
  terminated : Bool
  consumed : UInt64

-- @describe word
def run (input : Input) : Result :=
  let outcome := bcScanBody input.bytes.toList
  ⟨outcome.terminated, UInt64.ofNat outcome.consumed⟩

end ParserProofs.Runtime.BlockCommentScan
