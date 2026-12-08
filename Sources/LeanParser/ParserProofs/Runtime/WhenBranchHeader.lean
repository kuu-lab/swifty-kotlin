/-
Record-shaped when-branch-header start decision for the generated scan binding.
-/
import ParserProofs.WhenBranchHeader

namespace ParserProofs.Runtime.WhenBranchHeader

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  accept : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨if whStartsBranchHeader (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.WhenBranchHeader
