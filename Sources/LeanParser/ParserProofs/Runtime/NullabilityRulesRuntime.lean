import ParserProofs.NullabilityRules

namespace ParserProofs.Runtime.NullabilitySubtype

structure DecisionInput where
  lhs : ParserProofs.Nullability
  rhs : ParserProofs.Nullability

structure DecisionResult where
  accepted : Bool

-- @describe scalar ParserProofs.Runtime.NullabilitySubtype.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.nullabilitySubtype input.lhs input.rhs⟩

end ParserProofs.Runtime.NullabilitySubtype

namespace ParserProofs.Runtime.SubstituteNullability

structure SubstScalarInput where
  hasCapture : Bool
  hasEntry : Bool
  nullability : ParserProofs.ParamNullability
  concreteNullable : Bool

structure SubstScalarResult where
  outcome : ParserProofs.SubstOutcome

-- @describe scalar ParserProofs.Runtime.SubstituteNullability.run
def run (input : SubstScalarInput) : SubstScalarResult :=
  ⟨ParserProofs.substituteDecision
    input.hasCapture input.hasEntry input.nullability input.concreteNullable⟩

end ParserProofs.Runtime.SubstituteNullability

/-
Record-shaped LubNullability decision for the generated scalar binding.
-/
namespace ParserProofs.Runtime.LubNullability

structure DecisionInput where
  anyMarked : Bool
  anyCapable : Bool
  baseCapable : Bool

structure DecisionResult where
  decision : ParserProofs.LubWrap

-- @describe scalar ParserProofs.Runtime.LubNullability.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.lubWrapDecision input.anyMarked input.anyCapable input.baseCapable⟩

end ParserProofs.Runtime.LubNullability
