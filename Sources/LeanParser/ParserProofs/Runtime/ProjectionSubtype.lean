/-
Record-shaped ProjectionSubtype decision for the generated scalar binding.
-/
import ParserProofs.ProjectionSubtype

namespace ParserProofs.Runtime.ProjectionSubtype

structure DecisionInput where
  lhs : UInt8
  rhs : UInt8
  oracleForward : UInt8
  oracleBackward : UInt8

structure DecisionResult where
  tag : UInt8

private def decodeKind (tag : UInt8) : ParserProofs.ProjectionKind :=
  match tag.toNat with
  | 0 => .invariant
  | 1 => .out
  | 2 => .input
  | 3 => .star
  | _ => .invalid

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let oracle : ParserProofs.ProjectionOracle := ⟨isValid input.oracleForward, isValid input.oracleBackward⟩
  if ParserProofs.projectionSubtype (decodeKind input.lhs) (decodeKind input.rhs) oracle then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.ProjectionSubtype
