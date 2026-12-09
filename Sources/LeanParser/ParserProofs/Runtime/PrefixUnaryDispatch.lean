/-
Record-shaped prefix unary dispatch for the generated word binding.
-/
import ParserProofs.PrefixUnaryDispatch

namespace ParserProofs.Runtime.PrefixUnaryDispatch

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64

structure Result where
  action : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (puDispatch input.current.toNat input.next.toNat)⟩

end ParserProofs.Runtime.PrefixUnaryDispatch
