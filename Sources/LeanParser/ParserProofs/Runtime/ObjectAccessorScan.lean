/-
Record-shaped object accessor scan for the generated word binding.
-/
import ParserProofs.ObjectAccessorScan

namespace ParserProofs.Runtime.ObjectAccessorScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  startIndex : UInt64
  allowIncomplete : UInt8

structure Result where
  position : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (oaScan (input.tokens.toList.map UInt64.toNat) input.startIndex.toNat (input.allowIncomplete != 0))⟩

end ParserProofs.Runtime.ObjectAccessorScan
