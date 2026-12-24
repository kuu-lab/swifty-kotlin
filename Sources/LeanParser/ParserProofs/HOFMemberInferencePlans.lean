section

/- Original module: ComparatorMemberInference. -/

namespace ParserProofs.ComparatorMemberInference

inductive Member where
  | thenBy
  | thenByDescending
  | thenComparator
  | thenDescending
  | other
  deriving DecidableEq

inductive Plan where
  | skip
  | markOnly
  | selector
  | comparison
  | comparatorAndSelector
  deriving DecidableEq

def plan (member : Member) (argumentCount : Nat) (isLambdaOrCallableRef : Bool) : Plan :=
  match argumentCount, member, isLambdaOrCallableRef with
  | 1, .thenBy, true | 1, .thenByDescending, true => .selector
  | 1, .thenComparator, true | 1, .thenDescending, true => .comparison
  | 1, .other, true => .markOnly
  | 2, .thenBy, _ | 2, .thenByDescending, _ => .comparatorAndSelector
  | _, _, _ => .skip

theorem unsupported_arity (member : Member) (arity : Nat) (isLambdaOrCallableRef : Bool)
    (notOne : arity ≠ 1) (notTwo : arity ≠ 2) :
    plan member arity isLambdaOrCallableRef = .skip := by
  cases arity with
  | zero => cases member <;> cases isLambdaOrCallableRef <;> rfl
  | succ arity =>
      cases arity with
      | zero => exact (notOne rfl).elim
      | succ arity =>
          cases arity with
          | zero => exact (notTwo rfl).elim
          | succ arity => cases member <;> cases isLambdaOrCallableRef <;> rfl

theorem unary_plan_requires_lambda_or_callable_reference (member : Member) :
    plan member 1 false = .skip := by
  cases member <;> rfl

theorem two_arguments_select_only_key_comparator_overloads (member : Member)
    (isLambdaOrCallableRef : Bool) :
    plan member 2 isLambdaOrCallableRef = .comparatorAndSelector ↔
      member = .thenBy ∨ member = .thenByDescending := by
  cases member <;> simp [plan]

end ParserProofs.ComparatorMemberInference

end

section

/- Original module: StringHOFInference. -/

namespace ParserProofs.StringHOFInference

inductive CallKind where
  | overload | zipWithNext | windowed
  deriving DecidableEq

inductive LambdaParameters where
  | char | indexedChar | charPair | charSequence
  deriving DecidableEq

inductive LambdaResult where
  | boolean | nullableAny | any | explicit
  deriving DecidableEq

inductive CallResult where
  | int | string | list | sequence
  deriving DecidableEq

inductive ElementSource where
  | none | body | nonNullBody | explicit
  deriving DecidableEq

structure CallPlan where
  kind : CallKind
  parameters : LambdaParameters
  lambdaResult : LambdaResult
  result : CallResult
  element : ElementSource := .none
  refineLambdaArgument : Bool := false
  replaceUnconstrainedResult : Bool := false
  invalidTransformTypeArguments : Bool := false
  deriving DecidableEq

def mapPlan (parameters : LambdaParameters) (nonNull : Bool) (typeArgumentCount : Nat)
    (hasExplicitType hasExpectedType : Bool) : CallPlan :=
  let element :=
    if typeArgumentCount > 1 then .none
    else if hasExplicitType then .explicit
    else if nonNull then .nonNullBody
    else .body
  { kind := .overload, parameters, lambdaResult := .nullableAny, result := .list, element
    refineLambdaArgument := true
    replaceUnconstrainedResult := typeArgumentCount == 0 && !hasExpectedType }

def transformPlan (kind : CallKind) (parameters : LambdaParameters) (result : CallResult)
    (typeArgumentCount : Nat) (hasExplicitType : Bool) : CallPlan :=
  { kind, parameters, result
    lambdaResult := if hasExplicitType then .explicit else .any
    element := if hasExplicitType then .explicit else .body
    invalidTransformTypeArguments := typeArgumentCount > 1 }

def plan (name : String) (argumentCount : Nat) (isString isStringLike : Bool)
    (typeArgumentCount : Nat) (hasExplicitType _hasExpectedType : Bool) : Option CallPlan :=
  if argumentCount != 1 then none
  else if name == "zipWithNext" && (isString || isStringLike) then
    some (transformPlan .zipWithNext .charPair .list typeArgumentCount hasExplicitType)
  else none

theorem nonNullMapUsesBodyUnlessExplicit (count : Nat) (withinArity : count ≤ 1)
    (hasExplicitType hasExpectedType : Bool) :
    (mapPlan .char true count hasExplicitType hasExpectedType).element =
      (if hasExplicitType then .explicit else .nonNullBody) := by
  simp [mapPlan, Nat.not_lt.mpr withinArity]

theorem contextDoesNotDisableLambdaRefinement (parameters : LambdaParameters)
    (nonNull : Bool) (count : Nat) (hasExplicitType : Bool) :
    (mapPlan parameters nonNull count hasExplicitType true).refineLambdaArgument = true ∧
    (mapPlan parameters nonNull count hasExplicitType true).replaceUnconstrainedResult = false := by
  simp [mapPlan]

theorem excessiveExplicitTypesNeverSupplyMapElement (parameters : LambdaParameters)
    (nonNull : Bool) (count : Nat) (tooMany : 1 < count) (hasExpectedType : Bool) :
    (mapPlan parameters nonNull count true hasExpectedType).element = .none := by
  simp [mapPlan, tooMany]

theorem charSequenceUsesZipButNotWindowedSpecials :
    plan "map" 1 false true 0 false false = none ∧
    (plan "zipWithNext" 1 false true 0 false false).map (·.parameters) = some .charPair ∧
    plan "windowedSequence" 2 false true 0 false false = none := by
  decide

end ParserProofs.StringHOFInference

end
