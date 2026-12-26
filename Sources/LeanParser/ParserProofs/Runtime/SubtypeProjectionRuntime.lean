import SemaProofs.TypeRelationRules

namespace ParserProofs.Runtime.SubtypeDecomposition

structure DecompScalarInput where
  rightIsNullable : Bool
  shape : ParserProofs.SubtypeShape

structure DecompScalarResult where
  decomposition : ParserProofs.Decomposition

-- @describe scalar ParserProofs.Runtime.SubtypeDecomposition.run
def run (input : DecompScalarInput) : DecompScalarResult :=
  ⟨ParserProofs.decomposeToVariable input.rightIsNullable input.shape⟩

end ParserProofs.Runtime.SubtypeDecomposition

-- Original module: ParserProofs.Runtime.ProjectionSubtype
namespace ParserProofs.Runtime.ProjectionSubtype

structure DecisionInput where
  lhs : ParserProofs.ProjectionKind
  rhs : ParserProofs.ProjectionKind
  oracleForward : Bool
  oracleBackward : Bool

structure DecisionResult where
  accepted : Bool

-- @describe scalar ParserProofs.Runtime.ProjectionSubtype.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.projectionSubtype input.lhs input.rhs ⟨input.oracleForward, input.oracleBackward⟩⟩

end ParserProofs.Runtime.ProjectionSubtype
