import ParserProofs.SubtypeDecomposition

namespace ParserProofs.Runtime.SubtypeDecomposition

structure DecompScalarInput where
  rightIsNullable : Bool
  shape : ParserProofs.SubtypeShape

structure DecompScalarResult where
  decomposition : ParserProofs.Decomposition

-- @describe scalar
def run (input : DecompScalarInput) : DecompScalarResult :=
  ⟨ParserProofs.decomposeToVariable input.rightIsNullable input.shape⟩

end ParserProofs.Runtime.SubtypeDecomposition
