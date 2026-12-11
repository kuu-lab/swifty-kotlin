import ParserProofs.ContinuationBoundary

namespace ParserProofs.Runtime.ContinuationBoundary

structure Request where
  previous : List Nat
  nextFirst : UInt64
  nextSecond : UInt64
  oracle : UInt64

structure Decision where
  continues : Bool

-- @describe word
@[inline] def run (request : Request) : Decision :=
  let scan := ParserProofs.cbScanPrevious request.previous
  ⟨ParserProofs.cbDecideWithUnclosed scan.last scan.penultimate scan.hasUnclosed scan.hasDoWhilePrefix
    request.nextFirst.toNat request.nextSecond.toNat request.oracle.toNat⟩

end ParserProofs.Runtime.ContinuationBoundary
