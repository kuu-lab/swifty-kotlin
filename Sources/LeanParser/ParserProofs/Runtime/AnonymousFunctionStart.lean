/-
Record-shaped anonymous function start detection for the generated scan binding.
-/
import ParserProofs.AnonymousFunctionStart

namespace ParserProofs.Runtime.AnonymousFunctionStart

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  accepted : Bool

-- @describe word
def run (input : Input) : Result :=
  ⟨afStartsAnonymousFunction (input.tokens.toList.map UInt64.toNat)⟩

end ParserProofs.Runtime.AnonymousFunctionStart
