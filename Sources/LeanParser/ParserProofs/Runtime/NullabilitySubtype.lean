import ParserProofs.NullabilitySubtype

namespace ParserProofs.Runtime.NullabilitySubtype

structure DecisionInput where
  lhs : ParserProofs.Nullability
  rhs : ParserProofs.Nullability

structure DecisionResult where
  accepted : Bool

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.nullabilitySubtype input.lhs input.rhs⟩

end ParserProofs.Runtime.NullabilitySubtype
