/-
Record-shaped NullabilitySubtype decision for the generated scalar binding.
-/
import ParserProofs.NullabilitySubtype

namespace ParserProofs.Runtime.NullabilitySubtype

structure DecisionInput where
  lhs : UInt8
  rhs : UInt8

structure DecisionResult where
  tag : UInt8

private def decodeTag (tag : UInt8) : ParserProofs.Nullability :=
  match tag.toNat with
  | 0 => .nonNull
  | 1 => .nullable
  | _ => .platformType

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.nullabilitySubtype (decodeTag input.lhs) (decodeTag input.rhs) then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.NullabilitySubtype
