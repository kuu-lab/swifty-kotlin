/-
Record-shaped XML entity decode for the generated scan binding.
Scalars arrive as a word array of UTF-32 code units.
-/
import ParserProofs.XMLEntity

namespace ParserProofs.Runtime.XMLEntity

open ParserProofs.XMLEntity

structure Input where
  scalars : Array UInt64
  start : UInt64

structure Result where
  status : UInt64
  scalar : UInt64
  next : UInt64

private def statusCode : EntityStatus → Nat
  | .success => 0
  | .missingSemicolon => 1
  | .unknownEntity => 2
  | .notEntity => 3

private def scalarInputOf (scalars : Array UInt64) : ScalarInput :=
  ⟨scalars.size, fun index => scalars[index]!.toNat⟩

-- @describe word
def run (input : Input) : Result :=
  let plan := decodeEntityAt (scalarInputOf input.scalars) input.start.toNat
  ⟨UInt64.ofNat (statusCode plan.status), UInt64.ofNat plan.scalar, UInt64.ofNat plan.next⟩

end ParserProofs.Runtime.XMLEntity
