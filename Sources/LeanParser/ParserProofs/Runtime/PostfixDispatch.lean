/-
Record-shaped postfix dispatch for the generated word binding.
-/
import ParserProofs.PostfixDispatch

namespace ParserProofs.Runtime.PostfixDispatch

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64
  third : UInt64

structure Result where
  action : UInt64
  suffixStart : UInt64

-- @describe word
def run (input : Input) : Result :=
  let action := pfDispatchWords input.current.toNat input.next.toNat input.third.toNat
  ⟨UInt64.ofNat (pfEncodeAction action), if pfIsSuffixStart action then 1 else 0⟩

end ParserProofs.Runtime.PostfixDispatch
