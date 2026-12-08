/-
Record-shaped brace-less do-body scan for the generated scan binding.
-/
import ParserProofs.DoBodyScan

namespace ParserProofs.Runtime.DoBodyScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  consumed : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (dbsScanBody (input.tokens.toList.map UInt64.toNat))⟩

end ParserProofs.Runtime.DoBodyScan
