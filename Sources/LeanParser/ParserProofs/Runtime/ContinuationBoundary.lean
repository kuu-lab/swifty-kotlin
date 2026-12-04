import ParserProofs.ContinuationBoundary

namespace ParserProofs.Runtime.ContinuationBoundary

structure Request where
  previous : Array UInt64
  nextFirst : UInt64
  nextSecond : UInt64
  oracle : UInt64

structure Decision where
  continues : Bool

def run (request : Request) : Decision :=
  let previous := request.previous.toList.map UInt64.toNat
  let last := previous.getLast?.getD 0
  let penultimate := if previous.length >= 2 then
    (previous.drop (previous.length - 2)).head?.getD 0
  else 0
  ⟨ParserProofs.cbDecide previous last penultimate request.nextFirst.toNat
    request.nextSecond.toNat request.oracle.toNat⟩

end ParserProofs.Runtime.ContinuationBoundary
