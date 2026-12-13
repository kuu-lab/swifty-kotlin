/-
Record-shaped substitution nullability decision for the generated scalar binding.
-/
import ParserProofs.SubstituteNullability

namespace ParserProofs.Runtime.SubstituteNullability

structure SubstScalarInput where
  hasCapture : UInt8
  hasEntry : UInt8
  nullability : UInt8
  concreteNullable : UInt8

structure SubstScalarResult where
  outcome : UInt8

private def decodeNullability (tag : UInt8) : ParserProofs.ParamNullability :=
  match tag.toNat with
  | 0 => .nullable
  | 1 => .platformType
  | _ => .nonNull

-- @describe scalar
def run (input : SubstScalarInput) : SubstScalarResult :=
  match ParserProofs.substituteDecision
      (input.hasCapture != 0) (input.hasEntry != 0)
      (decodeNullability input.nullability) (input.concreteNullable != 0) with
  | .original => ⟨0⟩
  | .wrapNullable => ⟨1⟩
  | .useConcretePlain => ⟨2⟩
  | .adjustToPlatform => ⟨3⟩
  | .useConcreteNonNull => ⟨4⟩

end ParserProofs.Runtime.SubstituteNullability
