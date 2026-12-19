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
    (typeArgumentCount : Nat) (hasExplicitType hasExpectedType : Bool) : Option CallPlan :=
  if isStringLike && 2 <= argumentCount && argumentCount <= 4 then
    match name with
    | "windowed" =>
      some (transformPlan .windowed .charSequence .list typeArgumentCount hasExplicitType)
    | "windowedSequence" =>
      some (transformPlan .windowed .charSequence .sequence typeArgumentCount hasExplicitType)
    | _ => none
  else if argumentCount != 1 then none
  else if name == "zipWithNext" && (isString || isStringLike) then
    some (transformPlan .zipWithNext .charPair .list typeArgumentCount hasExplicitType)
  else if isString then
    match name with
    | "indexOfFirst" | "indexOfLast" => some ⟨.overload, .char, .boolean, .int, .none, false, false, false⟩
    | "takeWhile" | "dropWhile" | "trim" | "trimStart" | "trimEnd" =>
      some ⟨.overload, .char, .boolean, .string, .none, false, false, false⟩
    | "map" => some (mapPlan .char false typeArgumentCount hasExplicitType hasExpectedType)
    | "mapIndexed" => some (mapPlan .indexedChar false typeArgumentCount hasExplicitType hasExpectedType)
    | "mapNotNull" => some (mapPlan .char true typeArgumentCount hasExplicitType hasExpectedType)
    | _ => none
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

theorem charSequenceUsesZipAndWindowedSpecials :
    plan "map" 1 false true 0 false false = none ∧
    (plan "zipWithNext" 1 false true 0 false false).map (·.parameters) = some .charPair ∧
    (plan "windowedSequence" 2 false true 0 false false).map (·.result) = some .sequence := by
  decide

end ParserProofs.StringHOFInference
