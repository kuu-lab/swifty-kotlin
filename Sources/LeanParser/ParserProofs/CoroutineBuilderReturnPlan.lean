namespace ParserProofs.CoroutineBuilderReturnPlan

inductive BodySource where
  | missing
  | lambdaBody
  | functionValue
  deriving DecidableEq

def selectBody (isLambdaLiteral hasLambdaBodyType hasFunctionValueReturnType : Bool) : BodySource :=
  if isLambdaLiteral then
    if hasLambdaBodyType then .lambdaBody else .missing
  else if hasFunctionValueReturnType then .functionValue
  else .missing

inductive ReturnAction where
  | fallback
  | body
  | nullableBody
  | deferred
  deriving DecidableEq

def returnAction (isAsync isNullableTimeout : Bool) (body : BodySource) : ReturnAction :=
  if isAsync then .deferred
  else if body = .missing then .fallback
  else if isNullableTimeout then .nullableBody
  else .body

inductive DeferredAction where
  | fallback
  | projectElement
  | projectNullableAny
  deriving DecidableEq

def deferredAction (parameterCount argumentCount : Nat) (hasElement : Bool) : DeferredAction :=
  if parameterCount = 0 then .fallback
  else if hasElement then .projectElement
  else if argumentCount = parameterCount then .fallback
  else .projectNullableAny

theorem lambda_without_a_body_type_does_not_read_function_value (hasFunctionType : Bool) :
    selectBody true false hasFunctionType = .missing := rfl

theorem every_async_call_uses_deferred (isNullableTimeout : Bool) (body : BodySource) :
    returnAction true isNullableTimeout body = .deferred := rfl

theorem missing_non_async_body_keeps_fallback (isNullableTimeout : Bool) :
    returnAction false isNullableTimeout .missing = .fallback := rfl

theorem deferred_without_a_type_parameter_keeps_fallback (args : Nat) (hasElement : Bool) :
    deferredAction 0 args hasElement = .fallback := rfl

theorem deferred_uses_known_element (parameters args : Nat) :
    deferredAction (parameters + 1) args true = .projectElement := by
  simp [deferredAction]

theorem deferred_without_an_element_only_repairs_wrong_arity (parameters args : Nat) :
    deferredAction (parameters + 1) args false =
      if args = parameters + 1 then .fallback else .projectNullableAny := by
  simp [deferredAction]

end ParserProofs.CoroutineBuilderReturnPlan
