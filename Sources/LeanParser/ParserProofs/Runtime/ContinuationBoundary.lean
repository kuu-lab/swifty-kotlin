import ParserProofs.ContinuationBoundary

namespace ParserProofs.Runtime.ContinuationBoundary

structure Request where
  previous : List Nat
  nextFirst : UInt64
  nextSecond : UInt64
  oracle : UInt64

structure Decision where
  continues : Bool

private def lastPenultimate (previous : List Nat) : Nat × Nat :=
  previous.foldl (fun acc x => (x, acc.1)) (0, 0)

-- @describe word
@[inline] def run (request : Request) : Decision :=
  let previous := request.previous
  let (last, penultimate) := lastPenultimate previous
  ⟨ParserProofs.cbDecide previous last penultimate request.nextFirst.toNat
    request.nextSecond.toNat request.oracle.toNat⟩

end ParserProofs.Runtime.ContinuationBoundary
