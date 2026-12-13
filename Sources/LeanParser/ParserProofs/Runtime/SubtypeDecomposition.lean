/-
Record-shaped subtype decomposition decision for the generated scalar binding.
-/
import ParserProofs.SubtypeDecomposition

namespace ParserProofs.Runtime.SubtypeDecomposition

structure DecompScalarInput where
  rightIsNullable : UInt8
  shape : UInt8

structure DecompScalarResult where
  tag : UInt8

private def decodeShape (tag : UInt8) : ParserProofs.SubtypeShape :=
  match tag.toNat with
  | 0 => .typeParamNonNull
  | 1 => .typeParamOther
  | 2 => .nothingNullable
  | _ => .other

-- @describe scalar
def run (input : DecompScalarInput) : DecompScalarResult :=
  match ParserProofs.decomposeToVariable (input.rightIsNullable != 0) (decodeShape input.shape) with
  | .varToVar => ⟨0⟩
  | .nothingToVar => ⟨1⟩
  | .nonNullSubtypeToVar => ⟨2⟩
  | .subtypeToVar => ⟨3⟩

end ParserProofs.Runtime.SubtypeDecomposition
