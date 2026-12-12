/-
Record-shaped NullabilitySubtype decision for the generated scalar binding.
-/
import ParserProofs.NullabilitySubtype
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.NullabilitySubtype

structure DecisionInput where
  lhs : UInt8
  rhs : UInt8

structure DecisionResult where
  tag : UInt8

private def decodeTag (tag : UInt8) : ParserProofs.Nullability :=
  if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNonNull then .nonNull
  else if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNullable then .nullable
  else .platformType

private def isValid (tag : UInt8) : Bool :=
  tag.toNat != ParserProofs.GeneratedEnumCodes.nullabilityNonNull

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  if ParserProofs.nullabilitySubtype (decodeTag input.lhs) (decodeTag input.rhs) then ⟨1⟩ else ⟨0⟩

end ParserProofs.Runtime.NullabilitySubtype
