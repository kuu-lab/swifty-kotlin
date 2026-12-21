import ParserProofs.Runtime.DelegateMemberDispatch
import ParserProofs.Runtime.DelegateReceiverProjection

namespace ParserProofs.Runtime.DelegateMemberDispatch

theorem knownSlotTakesPrecedence (hasReceiver : Bool) (resolution : Resolution) :
    (plan true hasReceiver resolution).route = .knownInterfaceSlot := rfl

theorem unknownSlotRequestsResolver (hasReceiver : Bool) :
    (plan false hasReceiver .pending).route = .resolveVirtual := rfl

theorem resolvedVirtualUsesSameOperands (hasReceiver : Bool) :
    (plan false hasReceiver .virtual).argumentGroups =
      (plan true hasReceiver .pending).argumentGroups ∧
    (plan false hasReceiver .virtual).usesDispatchReceiver =
      (plan true hasReceiver .pending).usesDispatchReceiver := ⟨rfl, rfl⟩

theorem directKeepsCapturePrefix (hasReceiver : Bool) :
    (plan false hasReceiver .direct).argumentGroups =
      [.captures] ++ (if hasReceiver then [.dispatchReceiver] else []) ++
        [.delegateReceiver, .extraArguments] := by
  cases hasReceiver <;> rfl

end ParserProofs.Runtime.DelegateMemberDispatch

namespace ParserProofs.Runtime.DelegateReceiverProjection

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

end ParserProofs.Runtime.DelegateReceiverProjection
