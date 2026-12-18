import ParserProofs.NullabilitySubtype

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

theorem nominalProjection (lhs rhs : ParserProofs.Nullability) :
    plan true .nominal lhs rhs = .projectNominal ↔ nullabilitySubtype lhs rhs = true := by
  cases lhs <;> cases rhs <;> decide

theorem upperBoundCheck (actualIsNominal : Bool) (lhs rhs : ParserProofs.Nullability) :
    plan actualIsNominal .typeParameter lhs rhs = .checkUpperBounds ↔
      nullabilitySubtype lhs rhs = true := by
  cases actualIsNominal <;> cases lhs <;> cases rhs <;> decide

theorem capturedParameterUsesSubtyping (actualIsNominal : Bool)
    (lhs rhs : ParserProofs.Nullability) :
    plan actualIsNominal .capturedParameter lhs rhs = .checkSubtype := by
  cases actualIsNominal <;> rfl

theorem nonNominalActualUsesSubtypingForNominalTarget (lhs rhs : ParserProofs.Nullability) :
    plan false .nominal lhs rhs = .checkSubtype := rfl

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

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  match plan (input.actualIsNominal == 1) (decodeKind input.declaredKind)
      (decodeNullability input.actualNullability) (decodeNullability input.declaredNullability) with
  | .reject => ⟨0⟩
  | .projectNominal => ⟨1⟩
  | .checkUpperBounds => ⟨2⟩
  | .checkSubtype => ⟨3⟩

end ParserProofs.Runtime.DelegateReceiverProjection
