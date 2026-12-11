namespace ParserProofs.IncrementDecrementInference

inductive Receiver where
  | builtinNumeric
  | otherPrimitive
  | errorType
  | other
  deriving DecidableEq

inductive OperatorStatus where
  | pending
  | missing
  | diagnosed
  | incompatibleResult
  | compatibleErrorResult
  | compatibleResult
  deriving DecidableEq

inductive Action where
  | continueCompoundAssignment
  | resolveOperator
  | applyBuiltinValue
  | applyOperatorValue
  | applyOperatorUnit
  | rejectImmutable
  | rejectMissingOperator
  | rejectOperatorResult
  | emitOperatorDiagnostic
  deriving DecidableEq

def decide (receiver : Receiver) (operatorStatus : OperatorStatus)
    (isMutable returnsValue : Bool) : Action :=
  if receiver = .builtinNumeric then
    if !isMutable then .rejectImmutable
    else if returnsValue then .applyBuiltinValue
    else .continueCompoundAssignment
  else
    match operatorStatus with
    | .pending => .resolveOperator
    | .missing =>
      if receiver = .other then .rejectMissingOperator else .continueCompoundAssignment
    | .diagnosed => .emitOperatorDiagnostic
    | .incompatibleResult => .rejectOperatorResult
    | .compatibleErrorResult =>
      if returnsValue then .applyOperatorValue
      else if isMutable then .applyOperatorUnit
      else .rejectImmutable
    | .compatibleResult =>
      if !isMutable then .rejectImmutable
      else if returnsValue then .applyOperatorValue
      else .applyOperatorUnit

theorem builtin_does_not_resolve_operator (status : OperatorStatus) (mutable value : Bool) :
    decide .builtinNumeric status mutable value ≠ .resolveOperator := by
  cases mutable <;> cases value <;> simp [decide]

theorem mutable_builtin_statement_continues (status : OperatorStatus) :
    decide .builtinNumeric status true false = .continueCompoundAssignment := by
  rfl

theorem other_receiver_requires_operator (status : OperatorStatus)
    (h : status = .pending ∨ status = .missing) (mutable value : Bool) :
    decide .other status mutable value = .resolveOperator ∨
    decide .other status mutable value = .rejectMissingOperator := by
  rcases h with rfl | rfl
  · exact Or.inl rfl
  · exact Or.inr rfl

theorem invalid_operator_result_precedes_reassignment (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) (mutable value : Bool) :
    decide receiver .incompatibleResult mutable value = .rejectOperatorResult := by
  simp [decide, h]

theorem resolver_diagnostic_precedes_reassignment (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) (mutable value : Bool) :
    decide receiver .diagnosed mutable value = .emitOperatorDiagnostic := by
  simp [decide, h]

theorem compatible_operator_expression_uses_result (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) :
    decide receiver .compatibleResult true true = .applyOperatorValue := by
  simp [decide, h]

theorem compatible_operator_statement_uses_unit (receiver : Receiver)
    (h : receiver ≠ .builtinNumeric) :
    decide receiver .compatibleResult true false = .applyOperatorUnit := by
  simp [decide, h]

end ParserProofs.IncrementDecrementInference
