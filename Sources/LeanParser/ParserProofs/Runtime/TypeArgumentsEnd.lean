/-
Record-shaped type-arguments end scan for the generated scan binding.
-/
import ParserProofs.TypeArgumentsEnd

namespace ParserProofs.Runtime.TypeArgumentsEnd

open ParserProofs

structure Input where
  tokens : Array UInt64
  startPos : UInt64

structure Result where
  endIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (taScan (input.tokens.toList.map (·.toNat)) input.startPos.toNat)⟩

end ParserProofs.Runtime.TypeArgumentsEnd
