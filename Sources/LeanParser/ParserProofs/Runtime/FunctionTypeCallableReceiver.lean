/-
Record-shaped function type callable receiver scan for the generated scan binding.
-/
import ParserProofs.FunctionTypeCallableReceiver

namespace ParserProofs.Runtime.FunctionTypeCallableReceiver

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  matched : Bool
  closeIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  let (matched, closeIndex) := ftcrScanWords (input.tokens.toList.map UInt64.toNat)
  ⟨matched, UInt64.ofNat closeIndex⟩

end ParserProofs.Runtime.FunctionTypeCallableReceiver
