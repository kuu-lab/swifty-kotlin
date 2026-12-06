set_option warningAsError true

/-!
# Extension-call applicability policy

This module models the pure accept/reject policy of
`extensionCandidateMatchesCallShape`. The Swift host owns the symbol table,
AST, substitution, subtype, conversion, integer-literal and SAM oracles. Facts
are transported across the typed word ABI, and the action returned by Lean
tells the host which oracle is needed next. This keeps the original
short-circuit order without evaluating an expensive oracle more than once.
-/

namespace ParserProofs.ExtensionCallApplicability

/-- Syntactic shape of a call argument. -/
inductive ArgumentShape where
  | normal
  | lambda
  | callableRef
  deriving DecidableEq, Repr

/-- Oracle stage whose facts are available in this request. -/
inductive OracleStage where
  | initial
  | expectedSAM
  | subtype
  | conversion
  | integerLiteral
  | parameterSAM
  deriving DecidableEq, Repr

/-- What the host must do for the current argument. -/
inductive ArgumentAction where
  | accept
  | reject
  | needExpectedSAM
  | needSubtype
  | needConversion
  | needIntegerLiteral
  | needParameterSAM
  deriving DecidableEq, Repr

/-- Typed facts for one argument. Oracle result fields are meaningful only at
the corresponding stage; the action function never consumes them earlier. -/
structure ArgumentFacts where
  shape : ArgumentShape
  mappingFound : Bool
  rawTypeFound : Bool
  lambdaParametersEmpty : Bool
  lambdaParameterCount : Nat
  expectedIsFunctionType : Bool
  expectedFunctionParamCount : Nat
  expectedSAMFunctionFound : Bool
  expectedSAMFunctionParamCount : Nat
  expectedIsAny : Bool
  expectedIsError : Bool
  expectedContainsAnyTypeParam : Bool
  hasActualType : Bool
  actualIsError : Bool
  actualIsAny : Bool
  actualContainsAnyTypeParam : Bool
  parameterContainsAnyTypeParam : Bool
  isSpread : Bool
  subtypeMatch : Bool
  conversionAvailable : Bool
  integerLiteralFits : Bool
  actualIsFunctionType : Bool
  parameterSAMFunctionFound : Bool
  deriving DecidableEq, Repr

/-- Constructor explicit type arguments instantiate the class type parameters,
while function explicit type arguments instantiate only the function-owned
type parameters after the class prefix. -/
def explicitTypeParameterCount (isConstructor : Bool) (typeParameterCount classTypeParameterCount : Nat) : Nat :=
  if isConstructor then classTypeParameterCount else typeParameterCount - classTypeParameterCount

/-- The production guard runs only for a non-empty explicit type argument
list. An empty list therefore always matches. -/
def explicitTypeArgsMatch (hasExplicitTypeArgs isConstructor : Bool)
    (typeParameterCount classTypeParameterCount explicitTypeArgCount : Nat) : Bool :=
  !hasExplicitTypeArgs ||
    explicitTypeParameterCount isConstructor typeParameterCount classTypeParameterCount == explicitTypeArgCount

def structuralFactsValid (facts : ArgumentFacts) : Bool :=
  facts.mappingFound && facts.rawTypeFound

def lambdaArityMatches (parametersEmpty : Bool) (parameterCount functionParamCount : Nat) : Bool :=
  if parametersEmpty then
    functionParamCount <= 1
  else
    functionParamCount == parameterCount

/-- Lambda arity rule after the function type (direct or SAM) is known. -/
def lambdaVerdictWithArity (facts : ArgumentFacts) (functionParamCount : Nat) : ArgumentAction :=
  if lambdaArityMatches
      facts.lambdaParametersEmpty facts.lambdaParameterCount functionParamCount then
    .accept
  else
    .reject

/-- Direct function types take priority over a SAM conversion for a lambda. -/
def initialLambdaAction (facts : ArgumentFacts) : ArgumentAction :=
  if facts.expectedIsFunctionType then
    lambdaVerdictWithArity facts facts.expectedFunctionParamCount
  else
    .needExpectedSAM

/-- Once the expected-type SAM oracle has answered, a lambda without either a
function type or SAM shape is still tolerated for `Any`, `error`, and open
type-parameter expectations, exactly as in the production rule. -/
def expectedSAMLambdaAction (facts : ArgumentFacts) : ArgumentAction :=
  if facts.expectedIsFunctionType then
    lambdaVerdictWithArity facts facts.expectedFunctionParamCount
  else if facts.expectedSAMFunctionFound then
    lambdaVerdictWithArity facts facts.expectedSAMFunctionParamCount
  else if facts.expectedIsAny || facts.expectedIsError || facts.expectedContainsAnyTypeParam then
    .accept
  else
    .reject

/-- Non-lambda arguments bypass compatibility probing when their type facts
are permissive or incomplete. -/
def normalBypassesCompatibility (facts : ArgumentFacts) : Bool :=
  !facts.hasActualType ||
    facts.actualIsError ||
    facts.actualIsAny ||
    facts.expectedIsError ||
    facts.actualContainsAnyTypeParam ||
    facts.parameterContainsAnyTypeParam ||
    facts.isSpread

def initialNormalAction (facts : ArgumentFacts) : ArgumentAction :=
  if normalBypassesCompatibility facts then .accept else .needSubtype

/-- Compatibility probes run in the production order: subtype, general
function-argument conversion, integer-literal narrowing, then SAM. -/
def normalActionAtStage (stage : OracleStage) (facts : ArgumentFacts) : ArgumentAction :=
  if normalBypassesCompatibility facts then
    .accept
  else
    match stage with
    | .initial => .needSubtype
    | .expectedSAM => .reject
    | .subtype =>
        if facts.subtypeMatch then .accept else .needConversion
    | .conversion =>
        if facts.conversionAvailable then .accept else .needIntegerLiteral
    | .integerLiteral =>
        if facts.integerLiteralFits then .accept else .needParameterSAM
    | .parameterSAM =>
        if facts.actualIsFunctionType && facts.parameterSAMFunctionFound then .accept else .reject

/-- Dispatch the current argument facts at the oracle stage supplied by the
host. Structural failure precedes every syntactic and type-level rule. -/
def argumentActionAtStage (stage : OracleStage) (facts : ArgumentFacts) : ArgumentAction :=
  if !structuralFactsValid facts then
    .reject
  else
    match facts.shape with
    | .callableRef => .accept
    | .lambda =>
        match stage with
        | .initial => initialLambdaAction facts
        | .expectedSAM => expectedSAMLambdaAction facts
        | _ => expectedSAMLambdaAction facts
    | .normal => normalActionAtStage stage facts

theorem explicit_type_args_match_when_absent
    (isConstructor : Bool) (typeParameterCount classTypeParameterCount : Nat) :
    explicitTypeArgsMatch false isConstructor typeParameterCount classTypeParameterCount 0 = true := by
  simp [explicitTypeArgsMatch]

theorem constructor_explicit_type_args_use_class_count
    (typeParameterCount classTypeParameterCount explicitTypeArgCount : Nat) :
    explicitTypeArgsMatch true true typeParameterCount classTypeParameterCount explicitTypeArgCount =
      (classTypeParameterCount == explicitTypeArgCount) := by
  simp [explicitTypeArgsMatch, explicitTypeParameterCount]

theorem function_explicit_type_args_use_function_owned_count
    (typeParameterCount classTypeParameterCount explicitTypeArgCount : Nat) :
    explicitTypeArgsMatch true false typeParameterCount classTypeParameterCount explicitTypeArgCount =
      (typeParameterCount - classTypeParameterCount == explicitTypeArgCount) := by
  simp [explicitTypeArgsMatch, explicitTypeParameterCount]

theorem missing_mapping_rejects
    (stage : OracleStage) (facts : ArgumentFacts) (hmapping : facts.mappingFound = false) :
    argumentActionAtStage stage facts = .reject := by
  simp [argumentActionAtStage, structuralFactsValid, hmapping]

theorem missing_raw_type_rejects
    (stage : OracleStage) (facts : ArgumentFacts)
    (hmapping : facts.mappingFound = true) (hraw : facts.rawTypeFound = false) :
    argumentActionAtStage stage facts = .reject := by
  simp [argumentActionAtStage, structuralFactsValid, hmapping, hraw]

theorem callable_reference_accepts_before_type_oracles
    (facts : ArgumentFacts)
    (hmapping : facts.mappingFound = true) (hraw : facts.rawTypeFound = true)
    (hshape : facts.shape = .callableRef) :
    argumentActionAtStage .initial facts = .accept := by
  simp [argumentActionAtStage, structuralFactsValid, hmapping, hraw, hshape]

theorem missing_actual_type_accepts_without_subtype_probe
    (facts : ArgumentFacts) (hactual : facts.hasActualType = false) :
    normalActionAtStage .initial facts = .accept := by
  simp [normalActionAtStage, normalBypassesCompatibility, hactual]

theorem subtype_success_accepts_without_conversion_probe
    (facts : ArgumentFacts)
    (hbypass : normalBypassesCompatibility facts = false)
    (hsubtype : facts.subtypeMatch = true) :
    normalActionAtStage .subtype facts = .accept := by
  simp [normalActionAtStage, hbypass, hsubtype]

theorem subtype_failure_demands_conversion
    (facts : ArgumentFacts)
    (hbypass : normalBypassesCompatibility facts = false)
    (hsubtype : facts.subtypeMatch = false) :
    normalActionAtStage .subtype facts = .needConversion := by
  simp [normalActionAtStage, hbypass, hsubtype]

theorem conversion_failure_demands_integer_literal
    (facts : ArgumentFacts)
    (hbypass : normalBypassesCompatibility facts = false)
    (hconversion : facts.conversionAvailable = false) :
    normalActionAtStage .conversion facts = .needIntegerLiteral := by
  simp [normalActionAtStage, hbypass, hconversion]

theorem integer_literal_failure_demands_sam
    (facts : ArgumentFacts)
    (hbypass : normalBypassesCompatibility facts = false)
    (hinteger : facts.integerLiteralFits = false) :
    normalActionAtStage .integerLiteral facts = .needParameterSAM := by
  simp [normalActionAtStage, hbypass, hinteger]

theorem sam_fallback_requires_function_actual_and_sam_parameter
    (facts : ArgumentFacts)
    (hbypass : normalBypassesCompatibility facts = false)
    (hactualFunction : facts.actualIsFunctionType = true)
    (hsam : facts.parameterSAMFunctionFound = true) :
    normalActionAtStage .parameterSAM facts = .accept := by
  simp [normalActionAtStage, hbypass, hactualFunction, hsam]

theorem direct_lambda_type_beats_sam_probe
    (facts : ArgumentFacts) (hdirect : facts.expectedIsFunctionType = true) :
    initialLambdaAction facts = lambdaVerdictWithArity facts facts.expectedFunctionParamCount := by
  simp [initialLambdaAction, hdirect]

theorem indirect_lambda_needs_sam_probe
    (facts : ArgumentFacts) (hdirect : facts.expectedIsFunctionType = false) :
    initialLambdaAction facts = .needExpectedSAM := by
  simp [initialLambdaAction, hdirect]

end ParserProofs.ExtensionCallApplicability
