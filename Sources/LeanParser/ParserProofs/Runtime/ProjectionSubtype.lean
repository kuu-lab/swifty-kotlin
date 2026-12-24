import ParserProofs.TypeRelationRules

namespace ParserProofs.Runtime.ProjectionSubtype

structure DecisionInput where
  lhs : ParserProofs.ProjectionKind
  rhs : ParserProofs.ProjectionKind
  oracleForward : Bool
  oracleBackward : Bool

structure DecisionResult where
  accepted : Bool

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.projectionSubtype input.lhs input.rhs ⟨input.oracleForward, input.oracleBackward⟩⟩

end ParserProofs.Runtime.ProjectionSubtype
