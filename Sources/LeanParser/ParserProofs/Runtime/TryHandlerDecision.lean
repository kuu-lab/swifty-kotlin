/-
Record-shaped try-handler acceptance decision for the generated word binding.
-/
import ParserProofs.TryHandlerDecision

namespace ParserProofs.Runtime.TryHandlerDecision

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64

structure Result where
  isHandlerKeyword : UInt64
  accepts : UInt64

-- @describe word
def run (input : Input) : Result :=
  let outcome := thDecide input.current.toNat input.next.toNat
  ⟨if outcome.isHandlerKeyword then 1 else 0, if outcome.accepts then 1 else 0⟩

end ParserProofs.Runtime.TryHandlerDecision
