import SemaProofs.TypeRelationRules

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.DelegateReceiverProjection

inductive ReceiverKind where
  | other | nominal | typeParameter | capturedParameter

inductive Plan where
  | reject | projectNominal | checkUpperBounds | checkSubtype
  deriving DecidableEq

def plan (actualIsNominal : Bool) (declared : ReceiverKind)
    (actualNullability declaredNullability : ParserProofs.Nullability) : Plan :=
  match actualIsNominal, declared with
  | true, .nominal =>
    if nullabilitySubtype actualNullability declaredNullability then .projectNominal else .reject
  | _, .typeParameter =>
    if nullabilitySubtype actualNullability declaredNullability then .checkUpperBounds else .reject
  | _, _ => .checkSubtype

structure DecisionInput where
  actualIsNominal : UInt8
  declaredKind : UInt8
  actualNullability : UInt8
  declaredNullability : UInt8

structure DecisionResult where
  tag : UInt8

private def decodeKind (tag : UInt8) : ReceiverKind :=
  match tag.toNat with
  | 1 => .nominal
  | 2 => .typeParameter
  | 3 => .capturedParameter
  | _ => .other

private def decodeNullability (tag : UInt8) : ParserProofs.Nullability :=
  match tag.toNat with
  | 0 => .nonNull
  | 1 => .nullable
  | _ => .platformType

-- @describe scalar ParserProofs.Runtime.DelegateReceiverProjection.run
def run (input : DecisionInput) : DecisionResult :=
  match plan (input.actualIsNominal == 1) (decodeKind input.declaredKind)
      (decodeNullability input.actualNullability) (decodeNullability input.declaredNullability) with
  | .reject => ⟨0⟩
  | .projectNominal => ⟨1⟩
  | .checkUpperBounds => ⟨2⟩
  | .checkSubtype => ⟨3⟩

end ParserProofs.Runtime.DelegateReceiverProjection
end

section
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
end
