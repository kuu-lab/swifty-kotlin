/-
Record-shaped trailing-lambda acceptance for the generated scan binding.
-/
import ParserProofs.TrailingLambdaAcceptance

namespace ParserProofs.Runtime.TrailingLambdaAcceptance

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  accept : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨if tlaAccept (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.TrailingLambdaAcceptance
