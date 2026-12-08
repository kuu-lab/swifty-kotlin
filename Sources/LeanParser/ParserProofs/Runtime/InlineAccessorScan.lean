/-
Record-shaped inline accessor scan for the generated word binding.
-/
import ParserProofs.InlineAccessorScan

namespace ParserProofs.Runtime.InlineAccessorScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  sibling : UInt8

structure Result where
  position : UInt64

-- @describe word
def run (input : Input) : Result :=
  let tokens := input.tokens.toList.map UInt64.toNat
  ⟨UInt64.ofNat (iaScan tokens (input.sibling != 0))⟩

end ParserProofs.Runtime.InlineAccessorScan
