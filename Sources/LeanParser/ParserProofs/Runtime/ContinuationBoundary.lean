/-
Record-shaped continuation boundary decision for the generated scan binding.
-/
import ParserProofs.ContinuationBoundary

namespace ParserProofs.Runtime.ContinuationBoundary

open ParserProofs

structure Input where
  prevClasses : Array UInt64
  nextFirst : UInt64
  nextSecond : UInt64
  oracle : UInt64

structure Result where
  decision : Bool

-- @describe word
def run (input : Input) : Result :=
  let prev := input.prevClasses.toList.map UInt64.toNat
  let prevCount := input.prevClasses.size
  let prevLast := if prevCount > 0 then (input.prevClasses[prevCount - 1]!).toNat else 0
  let prevPrev := if prevCount > 1 then (input.prevClasses[prevCount - 2]!).toNat else 0
  ⟨cbDecide prev prevLast prevPrev input.nextFirst.toNat input.nextSecond.toNat input.oracle.toNat⟩

end ParserProofs.Runtime.ContinuationBoundary
