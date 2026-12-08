/-
Record-shaped when-branch body end scan for the generated scan binding.
-/
import ParserProofs.WhenBranchBodyEnd

namespace ParserProofs.Runtime.WhenBranchBodyEnd

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  endOffset : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (wbScanBodyEnd (input.words.toList.map (·.toNat)))⟩

end ParserProofs.Runtime.WhenBranchBodyEnd
