set_option warningAsError true

namespace ParserProofs.JVMInlineArgumentPlan

inductive ExpressionKind where
  | other
  | lambdaLiteral
  | nameRef
deriving Repr, DecidableEq

inductive ExplicitAction where
  | inlineLiteral
  | forwardedInlineLambda
  | ordinaryValue
deriving Repr, DecidableEq

inductive DefaultAction where
  | inlineLiteral
  | ordinaryValue
deriving Repr, DecidableEq

inductive PlanError where
  | invalidArgumentMapping
  | duplicateArgumentMapping
  | missingDefaultExpression
deriving Repr, DecidableEq

structure ParameterFacts where
  isNoinline : Bool
  isCrossinline : Bool
  typeIsTypeParam : Bool
  hasDefault : Bool
  defaultIsLambdaLiteral : Bool
deriving Repr, DecidableEq

structure ArgumentFacts where
  mappedParameter : Option Nat
  expressionKind : ExpressionKind
  isShadowed : Bool
  hasForwardBinding : Bool
deriving Repr, DecidableEq

structure ExplicitStep where
  sourceIndex : Nat
  parameterIndex : Nat
  action : ExplicitAction
deriving Repr, DecidableEq

structure DefaultStep where
  parameterIndex : Nat
  action : DefaultAction
deriving Repr, DecidableEq

structure Plan where
  explicit : List ExplicitStep
  defaults : List DefaultStep
deriving Repr, DecidableEq

inductive PlanResult where
  | invalid : PlanError → PlanResult
  | valid : Plan → PlanResult
deriving Repr, DecidableEq

def fallbackParameterFacts : ParameterFacts := ⟨false, false, false, false, false⟩

def parameterIndex (argument : ArgumentFacts) (sourceIndex : Nat) : Nat :=
  argument.mappedParameter.getD sourceIndex

def explicitAction (parameter : ParameterFacts) (argument : ArgumentFacts) : ExplicitAction :=
  let inlinesLambda := !parameter.isNoinline && !parameter.isCrossinline && !parameter.typeIsTypeParam
  if inlinesLambda && argument.expressionKind = .lambdaLiteral then
    .inlineLiteral
  else if inlinesLambda && argument.expressionKind = .nameRef && !argument.isShadowed && argument.hasForwardBinding then
    .forwardedInlineLambda
  else
    .ordinaryValue

def defaultAction (parameter : ParameterFacts) : DefaultAction :=
  if !parameter.isNoinline && !parameter.isCrossinline && parameter.defaultIsLambdaLiteral then
    .inlineLiteral
  else
    .ordinaryValue

def explicitMappingErrorFrom (parameterCount : Nat) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) (supplied : List Nat) : Option PlanError :=
  match arguments with
  | [] => none
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    if parameterCount ≤ index then
      some .invalidArgumentMapping
    else if supplied.contains index then
      some .duplicateArgumentMapping
    else
      explicitMappingErrorFrom parameterCount rest (sourceIndex + 1) (index :: supplied)

def explicitStepsFrom (parameters : List ParameterFacts) (arguments : List ArgumentFacts)
    (sourceIndex : Nat) : List ExplicitStep :=
  match arguments with
  | [] => []
  | argument :: rest =>
    let index := parameterIndex argument sourceIndex
    let parameter := parameters.getD index fallbackParameterFacts
    ⟨sourceIndex, index, explicitAction parameter argument⟩ :: explicitStepsFrom parameters rest (sourceIndex + 1)

def suppliedParameters (arguments : List ArgumentFacts) (sourceIndex : Nat) : List Nat :=
  match arguments with
  | [] => []
  | argument :: rest => parameterIndex argument sourceIndex :: suppliedParameters rest (sourceIndex + 1)

def missingDefaultErrorFrom (parameters : List ParameterFacts) (index : Nat) (supplied : List Nat) : Option PlanError :=
  match parameters with
  | [] => none
  | parameter :: rest =>
    if !supplied.contains index && !parameter.hasDefault then
      some .missingDefaultExpression
    else
      missingDefaultErrorFrom rest (index + 1) supplied

def defaultStepsFrom (parameters : List ParameterFacts) (index : Nat) (supplied : List Nat) : List DefaultStep :=
  match parameters with
  | [] => []
  | parameter :: rest =>
    if supplied.contains index then
      defaultStepsFrom rest (index + 1) supplied
    else
      ⟨index, defaultAction parameter⟩ :: defaultStepsFrom rest (index + 1) supplied

def planInlineArguments (parameters : List ParameterFacts) (arguments : List ArgumentFacts) : PlanResult :=
  match explicitMappingErrorFrom parameters.length arguments 0 [] with
  | some error => .invalid error
  | none =>
    match missingDefaultErrorFrom parameters 0 (suppliedParameters arguments 0) with
    | some error => .invalid error
    | none =>
      .valid ⟨explicitStepsFrom parameters arguments 0, defaultStepsFrom parameters 0 (suppliedParameters arguments 0)⟩

theorem explicit_steps_from_length (parameters : List ParameterFacts) (arguments : List ArgumentFacts) (sourceIndex : Nat) :
    (explicitStepsFrom parameters arguments sourceIndex).length = arguments.length := by
  induction arguments generalizing sourceIndex with
  | nil => rfl
  | cons _ tail ih => simp [explicitStepsFrom, ih]

theorem valid_plan_explicit_length (parameters : List ParameterFacts) (arguments : List ArgumentFacts)
    (plan : Plan) (planned : planInlineArguments parameters arguments = .valid plan) :
    plan.explicit.length = arguments.length := by
  unfold planInlineArguments at planned
  cases mappingError : explicitMappingErrorFrom parameters.length arguments 0 [] with
  | some _ =>
    rw [mappingError] at planned
    contradiction
  | none =>
    rw [mappingError] at planned
    cases missingError : missingDefaultErrorFrom parameters 0 (suppliedParameters arguments 0) with
    | some _ =>
      rw [missingError] at planned
      contradiction
    | none =>
      rw [missingError] at planned
      injection planned with planEquality
      rw [← planEquality]
      exact explicit_steps_from_length parameters arguments 0

theorem explicit_lambda_literal_inlines_when_eligible :
    explicitAction ⟨false, false, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .inlineLiteral := by
  rfl

theorem type_parameter_explicit_lambda_literal_is_ordinary (noinline crossinline hasDefault defaultLambda : Bool) :
    explicitAction ⟨noinline, crossinline, true, hasDefault, defaultLambda⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  cases noinline <;> cases crossinline <;> simp [explicitAction]

theorem noinline_lambda_literal_is_ordinary :
    explicitAction ⟨true, false, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  rfl

theorem crossinline_lambda_literal_is_ordinary :
    explicitAction ⟨false, true, false, false, false⟩ ⟨none, .lambdaLiteral, false, false⟩ = .ordinaryValue := by
  rfl

theorem unshadowed_bound_name_ref_forwards :
    explicitAction ⟨false, false, false, false, false⟩ ⟨none, .nameRef, false, true⟩ = .forwardedInlineLambda := by
  rfl

theorem shadowed_name_ref_is_ordinary (parameter : ParameterFacts) (bound : Bool) :
    explicitAction parameter ⟨none, .nameRef, true, bound⟩ = .ordinaryValue := by
  simp [explicitAction]

theorem unbound_name_ref_is_ordinary (parameter : ParameterFacts) :
    explicitAction parameter ⟨none, .nameRef, false, false⟩ = .ordinaryValue := by
  simp [explicitAction]

theorem type_parameter_default_lambda_still_inlines :
    defaultAction ⟨false, false, true, true, true⟩ = .inlineLiteral := by
  rfl

theorem noinline_default_lambda_is_ordinary :
    defaultAction ⟨true, false, false, true, true⟩ = .ordinaryValue := by
  rfl

theorem crossinline_default_lambda_is_ordinary :
    defaultAction ⟨false, true, false, true, true⟩ = .ordinaryValue := by
  rfl

theorem non_lambda_default_is_ordinary :
    defaultAction ⟨false, false, false, true, false⟩ = .ordinaryValue := by
  rfl

theorem duplicate_mapping_is_rejected :
    explicitMappingErrorFrom 2 [⟨some 0, .other, false, false⟩, ⟨some 0, .other, false, false⟩] 0 [] =
      some .duplicateArgumentMapping := by
  rfl

theorem out_of_range_mapping_is_rejected :
    explicitMappingErrorFrom 1 [⟨some 1, .other, false, false⟩] 0 [] =
      some .invalidArgumentMapping := by
  rfl

theorem omitted_parameter_without_default_is_rejected :
    missingDefaultErrorFrom [⟨false, false, false, false, false⟩] 0 [] =
      some .missingDefaultExpression := by
  rfl

theorem call_site_order_precedes_declaration_order_defaults :
    planInlineArguments
      [⟨false, false, false, true, false⟩, ⟨false, false, false, true, true⟩, ⟨false, false, false, true, false⟩]
      [⟨some 2, .lambdaLiteral, false, false⟩, ⟨some 0, .other, false, false⟩] =
      .valid ⟨
        [⟨0, 2, .inlineLiteral⟩, ⟨1, 0, .ordinaryValue⟩],
        [⟨1, .inlineLiteral⟩]
      ⟩ := by
  native_decide

theorem default_steps_skip_supplied_parameters :
    defaultStepsFrom [⟨false, false, false, true, true⟩, ⟨false, false, false, true, false⟩, ⟨false, false, false, true, true⟩] 0 [1] =
      [⟨0, .inlineLiteral⟩, ⟨2, .inlineLiteral⟩] := by
  native_decide

end ParserProofs.JVMInlineArgumentPlan
