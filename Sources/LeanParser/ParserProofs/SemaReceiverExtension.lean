import Std

set_option warningAsError true

/- Consolidated ReceiverExtension modules. Declarations remain in their original namespaces. -/

namespace ParserProofs

structure ArrayMemberFallbackDecision where
  supported : UInt8
  arityValid : UInt8
  returnsCollection : UInt8
  resultKind : UInt8
  deriving DecidableEq, Repr

def isKnownArrayMemberTag (tag : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 => true
  | _ => false

def arrayMemberArityIsValid (tag argumentCount : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 7 | 10 | 11 => argumentCount == 0
  | 3 => argumentCount == 0 || argumentCount == 1 || argumentCount == 2
  | 4 => argumentCount == 2
  | 5 => argumentCount == 1 || argumentCount == 2 || argumentCount == 3 || argumentCount == 4
  | 6 | 8 | 9 => argumentCount == 1
  | _ => false

def arrayMemberReturnsCollection (tag : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 3 | 4 => true
  | _ => false

def arrayMemberResultKind (tag : UInt8) : UInt8 :=
  match tag with
  | 1 => 7
  | 2 => 8
  | 3 | 4 => 6
  | 6 => 3
  | 7 => 1
  | 8 => 5
  | 9 | 10 => 2
  | 11 => 4
  | _ => 0

def arrayMemberFallbackDecision (tag argumentCount : UInt8) : ArrayMemberFallbackDecision :=
  let supported := isKnownArrayMemberTag tag
  {
    supported := if supported then 1 else 0
    arityValid := if supported && arrayMemberArityIsValid tag argumentCount then 1 else 0
    returnsCollection := if supported && arrayMemberReturnsCollection tag then 1 else 0
    resultKind := arrayMemberResultKind tag
  }

end ParserProofs

namespace ParserProofs.ComponentOperatorExtension

structure Candidate where
  symbol : UInt32
  isFunction : Bool
  isOperator : Bool
  receiverMatches : Bool

def Candidate.isEligible (candidate : Candidate) : Bool :=
  candidate.isFunction && candidate.isOperator && candidate.receiverMatches

def scopedWinner (candidates : List Candidate) : Option UInt32 :=
  (candidates.find? Candidate.isEligible).map Candidate.symbol

def fallbackWinner (candidates : List Candidate) : Option UInt32 :=
  candidates.foldl (fun best candidate =>
    if candidate.isEligible then
      some (best.elim candidate.symbol fun previous =>
        if candidate.symbol.toInt32 < previous.toInt32 then candidate.symbol else previous)
    else best) none

def select [Monad m] (inScope fallback : m (List Candidate)) : m (Option UInt32) := do
  match scopedWinner (← inScope) with
  | some winner => pure (some winner)
  | none => return fallbackWinner (← fallback)

theorem eligibleHeadWins (candidate : Candidate) (rest : List Candidate)
    (eligible : candidate.isEligible = true) :
    scopedWinner (candidate :: rest) = some candidate.symbol := by
  simp [scopedWinner, List.find?, eligible]

theorem ineligibleHeadIsSkipped (candidate : Candidate) (rest : List Candidate)
    (ineligible : candidate.isEligible = false) :
    scopedWinner (candidate :: rest) = scopedWinner rest := by
  simp [scopedWinner, List.find?, ineligible]

end ParserProofs.ComponentOperatorExtension

set_option warningAsError true

/-!
# Definitely-null receiver declared-member probe

This module owns the deterministic control-flow decisions of the Sema probe for
a receiver whose flow type collapsed to `Nothing?`. Swift remains responsible
for reading declarations and visibility, collecting candidates, and invoking
the overload resolver. The proofs here pin down when those expensive steps are
reached, how visible candidates outrank inaccessible private candidates, and
how the resolver result is mapped back to the probe outcome.
-/

namespace ParserProofs.DefinitelyNullReceiverMemberProbe

inductive NullnessGateAction where
  | none
  | queryDeclaredType
  deriving DecidableEq, Repr

inductive PreLookupAction where
  | none
  | lookupDeclaredMembers
  deriving DecidableEq, Repr

inductive CandidateAction where
  | none
  | resolveAccessible
  | inaccessiblePrivate
  deriving DecidableEq, Repr

inductive ResolverOutcome where
  | none
  | unsafeCall
  deriving DecidableEq, Repr

structure CandidateFact where
  hasSymbol : Bool
  accessible : Bool
  isPrivate : Bool
  deriving DecidableEq, Repr

structure CandidateSelection where
  action : CandidateAction
  inaccessiblePrivateIndex : Option Nat
  accessibleIndexes : List Nat
  deriving DecidableEq, Repr

/-- The first gate uses only facts already available before reading the
    receiver declaration. `queryDeclaredType` is permission to perform that
    declaration lookup, not permission to collect declared members yet. -/
def nullnessGate (safeCall lookupReceiverIsNullableNothing : Bool) : NullnessGateAction :=
  if safeCall then
    .none
  else if !lookupReceiverIsNullableNothing then
    .none
  else
    .queryDeclaredType

/-- The second gate runs after Swift has performed the declaration lookup
    permitted by `nullnessGate`. -/
def declaredTypeGate (hasDeclaredType : Bool) : PreLookupAction :=
  if hasDeclaredType then
    .lookupDeclaredMembers
  else
    .none

/-- The composed pre-lookup decision. Runtime calls the two gates separately
    so the declaration lookup remains lazy in exactly the same way as the
    original short-circuiting Swift guard. -/
def preLookupAction
    (safeCall lookupReceiverIsNullableNothing hasDeclaredType : Bool) : PreLookupAction :=
  match nullnessGate safeCall lookupReceiverIsNullableNothing with
  | .none => .none
  | .queryDeclaredType => declaredTypeGate hasDeclaredType

def isAccessibleCandidate (fact : CandidateFact) : Bool :=
  fact.hasSymbol && fact.accessible

def isInaccessiblePrivateCandidate (fact : CandidateFact) : Bool :=
  fact.hasSymbol && fact.isPrivate && !fact.accessible

/-- Indexes are produced from `List.range`, so the filter result retains the
    original candidate order. -/
def accessibleIndexes (facts : List CandidateFact) : List Nat :=
  (List.range facts.length).filter fun index =>
    match facts[index]? with
    | some fact => isAccessibleCandidate fact
    | none => false

/-- Indexes are produced from `List.range`, so the first result is the first
    inaccessible private candidate in declaration lookup order. -/
def inaccessiblePrivateIndexes (facts : List CandidateFact) : List Nat :=
  (List.range facts.length).filter fun index =>
    match facts[index]? with
    | some fact => isInaccessiblePrivateCandidate fact
    | none => false

def firstInaccessiblePrivateIndex (facts : List CandidateFact) : Option Nat :=
  (inaccessiblePrivateIndexes facts).head?

/-- Resolution is reachable only when at least one accessible candidate exists.
    Otherwise the first inaccessible private candidate is reported, and only
    the absence of both kinds leaves the ordinary fallback untouched. -/
def selectCandidateFacts (facts : List CandidateFact) : CandidateSelection :=
  let accessible := accessibleIndexes facts
  match accessible with
  | _ :: _ =>
      { action := .resolveAccessible
        inaccessiblePrivateIndex := none
        accessibleIndexes := accessible }
  | [] =>
      match firstInaccessiblePrivateIndex facts with
      | some index =>
          { action := .inaccessiblePrivate
            inaccessiblePrivateIndex := some index
            accessibleIndexes := [] }
      | none =>
          { action := .none
            inaccessiblePrivateIndex := none
            accessibleIndexes := [] }

/-- A chosen callee always proves member applicability. Without one, only the
    resolver's ambiguous-overload diagnostic still proves that a declared member
    shape was reached; every other failure is the ordinary fallback. -/
def resolverOutcome (chosenCallee ambiguousOverloadDiagnostic : Bool) : ResolverOutcome :=
  if chosenCallee then
    .unsafeCall
  else if ambiguousOverloadDiagnostic then
    .unsafeCall
  else
    .none

def nullnessGateActionToUInt64 : NullnessGateAction → UInt64
  | .none => 0
  | .queryDeclaredType => 1

def preLookupActionToUInt64 : PreLookupAction → UInt64
  | .none => 0
  | .lookupDeclaredMembers => 1

def candidateActionToUInt64 : CandidateAction → UInt64
  | .none => 0
  | .resolveAccessible => 1
  | .inaccessiblePrivate => 2

def resolverOutcomeToUInt64 : ResolverOutcome → UInt64
  | .none => 0
  | .unsafeCall => 1

theorem nullness_gate_exactly_when_receiver_facts_hold
    (safeCall lookupReceiverIsNullableNothing : Bool) :
    nullnessGate safeCall lookupReceiverIsNullableNothing = .queryDeclaredType ↔
      safeCall = false ∧ lookupReceiverIsNullableNothing = true := by
  cases safeCall <;> cases lookupReceiverIsNullableNothing <;> simp [nullnessGate]

theorem lookup_action_exactly_when_all_inputs_hold
    (safeCall lookupReceiverIsNullableNothing hasDeclaredType : Bool) :
    preLookupAction safeCall lookupReceiverIsNullableNothing hasDeclaredType =
        .lookupDeclaredMembers ↔
      safeCall = false ∧ lookupReceiverIsNullableNothing = true ∧ hasDeclaredType = true := by
  cases safeCall <;> cases lookupReceiverIsNullableNothing <;> cases hasDeclaredType <;>
    simp [preLookupAction, nullnessGate, declaredTypeGate]

theorem safe_call_never_reaches_lookup
    (lookupReceiverIsNullableNothing hasDeclaredType : Bool) :
    preLookupAction true lookupReceiverIsNullableNothing hasDeclaredType = .none := rfl

theorem non_nullable_nothing_never_reaches_lookup (hasDeclaredType : Bool) :
    preLookupAction false false hasDeclaredType = .none := rfl

theorem missing_declared_type_never_reaches_lookup :
    preLookupAction false true false = .none := rfl

theorem accessibleIndexes_in_range (facts : List CandidateFact) (index : Nat)
    (member : index ∈ accessibleIndexes facts) : index < facts.length := by
  exact List.mem_range.mp (List.mem_filter.mp member).1

theorem inaccessiblePrivateIndexes_in_range (facts : List CandidateFact) (index : Nat)
    (member : index ∈ inaccessiblePrivateIndexes facts) : index < facts.length := by
  exact List.mem_range.mp (List.mem_filter.mp member).1

theorem accessibleIndexes_are_in_lookup_order (facts : List CandidateFact) :
    (accessibleIndexes facts).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem inaccessiblePrivateIndexes_are_in_lookup_order (facts : List CandidateFact) :
    (inaccessiblePrivateIndexes facts).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem accessibleIndexes_are_accessible (facts : List CandidateFact) (index : Nat)
    (fact : CandidateFact)
    (member : index ∈ accessibleIndexes facts)
    (atElem : facts[index]? = some fact) :
    isAccessibleCandidate fact = true := by
  have predicate := (List.mem_filter.mp member).2
  simpa [accessibleIndexes, atElem] using predicate

theorem inaccessiblePrivateIndexes_are_private_and_inaccessible
    (facts : List CandidateFact) (index : Nat) (fact : CandidateFact)
    (member : index ∈ inaccessiblePrivateIndexes facts)
    (atElem : facts[index]? = some fact) :
    isInaccessiblePrivateCandidate fact = true := by
  have predicate := (List.mem_filter.mp member).2
  simpa [inaccessiblePrivateIndexes, atElem] using predicate

theorem accessible_candidates_select_resolution (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).action = .resolveAccessible := by
  unfold selectCandidateFacts
  cases head : accessibleIndexes facts with
  | nil => exact absurd head nonempty
  | cons first rest => rfl

theorem accessible_candidates_outrank_inaccessible_private (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).action ≠ .inaccessiblePrivate := by
  rw [accessible_candidates_select_resolution facts nonempty]
  intro impossible
  cases impossible

theorem resolution_uses_accessible_indexes_in_order (facts : List CandidateFact)
    (nonempty : accessibleIndexes facts ≠ []) :
    (selectCandidateFacts facts).accessibleIndexes = accessibleIndexes facts := by
  unfold selectCandidateFacts
  cases head : accessibleIndexes facts with
  | nil => exact absurd head nonempty
  | cons first rest => rfl

theorem inaccessible_private_selected_when_no_accessible (facts : List CandidateFact)
    (index : Nat)
    (noAccessible : accessibleIndexes facts = [])
    (firstPrivate : firstInaccessiblePrivateIndex facts = some index) :
    selectCandidateFacts facts =
      { action := .inaccessiblePrivate
        inaccessiblePrivateIndex := some index
        accessibleIndexes := [] } := by
  simp [selectCandidateFacts, noAccessible, firstPrivate]

theorem no_candidates_or_only_non_private_inaccessible_selects_none
    (facts : List CandidateFact)
    (noAccessible : accessibleIndexes facts = [])
    (noPrivate : firstInaccessiblePrivateIndex facts = none) :
    selectCandidateFacts facts =
      { action := .none
        inaccessiblePrivateIndex := none
        accessibleIndexes := [] } := by
  simp [selectCandidateFacts, noAccessible, noPrivate]

theorem chosen_callee_is_unsafe_call (ambiguousOverloadDiagnostic : Bool) :
    resolverOutcome true ambiguousOverloadDiagnostic = .unsafeCall := rfl

theorem ambiguous_overload_diagnostic_is_unsafe_call :
    resolverOutcome false true = .unsafeCall := rfl

theorem other_resolver_failure_is_normal_fallback :
    resolverOutcome false false = .none := rfl

theorem resolver_outcome_exactly_unsafe_cases
    (chosenCallee ambiguousOverloadDiagnostic : Bool) :
    resolverOutcome chosenCallee ambiguousOverloadDiagnostic = .unsafeCall ↔
      chosenCallee = true ∨ ambiguousOverloadDiagnostic = true := by
  cases chosenCallee <;> cases ambiguousOverloadDiagnostic <;> simp [resolverOutcome]

end ParserProofs.DefinitelyNullReceiverMemberProbe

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

set_option warningAsError true

/-!
# Extension shadow filter

Models `shadowFilteredExtensionCandidates` in
`CallTypeChecker+ExtensionCallCandidatesAndFallback.swift`: a bundled or
imported stdlib extension candidate is suppressed only when the candidate
list also carries a user-side (non-bundled) twin whose callable signature
matches exactly.

Every compared component is an opaque equality token interned by the Swift
caller, because the filter only ever tests components for equality:

- `id` — symbol identity. Two entries with the same identity never suppress
  each other, which is what keeps duplicate entries of one symbol alive.
- `fqName` — fully qualified name of the declaring symbol.
- `receiver` / `params` / `returnType` — receiver type, parameter type list,
  and return type of the signature.
- `typeParamArity` — number of type parameters.
- `isSuspend` — suspend modifier.
- `isBundled` — bundled or imported stdlib provenance, computed host-side.
- `signaturePresent` — both the symbol and its function signature were
  resolved; a missing signature can never match, mirroring the `guard`
  short-circuit in `sameCallableSignature`.
-/

namespace ParserProofs.ExtensionShadowFilter

structure ShadowCandidate where
  id : Nat
  fqName : Nat
  receiver : Nat
  params : Nat
  returnType : Nat
  typeParamArity : Nat
  isSuspend : Bool
  isBundled : Bool
  signaturePresent : Bool
  deriving Repr, DecidableEq

/-- Mirror of `sameCallableSignature`: both sides must carry a resolved
    signature and every compared component must match exactly. -/
def sameSignature (a b : ShadowCandidate) : Bool :=
  a.signaturePresent && b.signaturePresent &&
    a.fqName == b.fqName && a.receiver == b.receiver &&
    a.params == b.params && a.returnType == b.returnType &&
    a.typeParamArity == b.typeParamArity && a.isSuspend == b.isSuspend

/-- A user-side twin of `c`: a different symbol identity that is not bundled
    and shares the exact callable signature. -/
def isUserTwin (c other : ShadowCandidate) : Bool :=
  other.id != c.id && other.isBundled == false && sameSignature c other

def hasUserTwin (candidates : List ShadowCandidate) (c : ShadowCandidate) : Bool :=
  candidates.any fun other => isUserTwin c other

/-- Mirror of the outer `filter`: non-bundled candidates always survive;
    bundled candidates survive only when no user-side twin is present. -/
def keep (candidates : List ShadowCandidate) (c : ShadowCandidate) : Bool :=
  !c.isBundled || !hasUserTwin candidates c

def shadowFilter (candidates : List ShadowCandidate) : List ShadowCandidate :=
  candidates.filter (keep candidates)

/-- Positions of the surviving candidates, pairing each entry with its index
    before filtering so duplicates keep their distinct positions. -/
def survivorIndices (candidates : List ShadowCandidate) : List Nat :=
  (candidates.zipIdx.filter fun pair => keep candidates pair.1).map Prod.snd

theorem sameSignature_iff (a b : ShadowCandidate) :
    sameSignature a b = true ↔
      a.signaturePresent = true ∧ b.signaturePresent = true ∧
      a.fqName = b.fqName ∧ a.receiver = b.receiver ∧
      a.params = b.params ∧ a.returnType = b.returnType ∧
      a.typeParamArity = b.typeParamArity ∧ a.isSuspend = b.isSuspend := by
  unfold sameSignature
  simp only [Bool.and_eq_true, beq_iff_eq]
  constructor
  · intro h
    exact ⟨h.1.1.1.1.1.1.1, h.1.1.1.1.1.1.2, h.1.1.1.1.1.2, h.1.1.1.1.2,
      h.1.1.1.2, h.1.1.2, h.1.2, h.2⟩
  · intro h
    exact ⟨⟨⟨⟨⟨⟨⟨h.1, h.2.1⟩, h.2.2.1⟩, h.2.2.2.1⟩, h.2.2.2.2.1⟩, h.2.2.2.2.2.1⟩, h.2.2.2.2.2.2.1⟩, h.2.2.2.2.2.2.2⟩

private theorem sameSignature_symm_true (a b : ShadowCandidate)
    (h : sameSignature a b = true) : sameSignature b a = true := by
  obtain ⟨siga, sigb, fq, recv, params, ret, arity, susp⟩ := (sameSignature_iff a b).mp h
  exact (sameSignature_iff b a).mpr ⟨sigb, siga, fq.symm, recv.symm, params.symm, ret.symm, arity.symm, susp.symm⟩

theorem sameSignature_comm (a b : ShadowCandidate) :
    sameSignature a b = sameSignature b a := by
  cases ha : sameSignature a b <;> cases hb : sameSignature b a
  · rfl
  · have derived := sameSignature_symm_true b a hb
    rw [ha] at derived
    exact Bool.noConfusion derived
  · have derived := sameSignature_symm_true a b ha
    rw [hb] at derived
    exact Bool.noConfusion derived
  · rfl

theorem sameSignature_false_of_missing_signature (a b : ShadowCandidate)
    (h : a.signaturePresent = false ∨ b.signaturePresent = false) :
    sameSignature a b = false := by
  unfold sameSignature
  rcases h with h | h <;> simp [h]

theorem isUserTwin_requires_distinct_id (c other : ShadowCandidate)
    (h : isUserTwin c other = true) : other.id ≠ c.id := by
  unfold isUserTwin at h
  simp only [Bool.and_eq_true, bne_iff_ne] at h
  exact h.1.1

theorem isUserTwin_requires_user_provenance (c other : ShadowCandidate)
    (h : isUserTwin c other = true) : other.isBundled = false := by
  unfold isUserTwin at h
  simp only [Bool.and_eq_true, beq_iff_eq] at h
  exact h.1.2

/-- Non-bundled candidates are never suppressed. -/
theorem mem_shadowFilter_of_not_bundled (candidates : List ShadowCandidate) (c : ShadowCandidate)
    (mem : c ∈ candidates) (notBundled : c.isBundled = false) :
    c ∈ shadowFilter candidates := by
  unfold shadowFilter
  rw [List.mem_filter]
  exact ⟨mem, by simp [keep, notBundled]⟩

/-- A bundled candidate survives exactly when no user-side twin exists in
    the candidate list. -/
theorem mem_shadowFilter_iff_bundled (candidates : List ShadowCandidate) (c : ShadowCandidate)
    (mem : c ∈ candidates) (bundled : c.isBundled = true) :
    c ∈ shadowFilter candidates ↔ hasUserTwin candidates c = false := by
  unfold shadowFilter
  rw [List.mem_filter]
  constructor
  · intro h
    have kept := h.2
    simp only [keep, bundled, Bool.not_true, Bool.false_or] at kept
    simpa using kept
  · intro noTwin
    exact ⟨mem, by simp [keep, bundled, noTwin]⟩

/-- Candidate order and duplicates are preserved verbatim: the output is a
    sublist of the input, so no entry is reordered, duplicated away, or
    invented. -/
theorem shadowFilter_sublist (candidates : List ShadowCandidate) :
    List.Sublist (shadowFilter candidates) candidates :=
  List.filter_sublist

theorem shadowFilter_length_le (candidates : List ShadowCandidate) :
    (shadowFilter candidates).length ≤ candidates.length :=
  (shadowFilter_sublist candidates).length_le

/-- A lone candidate can never suppress itself: suppression requires a
    different symbol identity, so singleton lists survive unchanged. -/
theorem shadowFilter_singleton (c : ShadowCandidate) :
    shadowFilter [c] = [c] := by
  unfold shadowFilter
  suffices keep [c] c = true by simp [this]
  cases hb : c.isBundled with
  | false => simp [keep, hb]
  | true =>
    simp only [keep, hb, Bool.not_true, Bool.false_or, Bool.not_eq_true]
    simp [hasUserTwin, isUserTwin]

theorem shadowFilter_nil : shadowFilter [] = [] := rfl

/-- Entries sharing the candidate's own symbol identity never form a twin,
    even when they are user-side and signature-identical: duplicate entries
    of one symbol do not suppress each other. -/
theorem not_userTwin_of_same_id (c other : ShadowCandidate) (sameId : other.id = c.id) :
    isUserTwin c other = false := by
  unfold isUserTwin
  simp [sameId]

/-- Positions reported by `survivorIndices` are exactly the positions whose
    entry survives the value-level filter. -/
theorem mem_survivorIndices_iff (candidates : List ShadowCandidate) (i : Nat) :
    i ∈ survivorIndices candidates ↔
      ∃ c, candidates[i]? = some c ∧ keep candidates c = true := by
  unfold survivorIndices
  simp only [List.mem_map, List.mem_filter, Prod.exists]
  constructor
  · intro h
    obtain ⟨c, j, ⟨inZip, kept⟩, eq⟩ := h
    have lookup : candidates[j]? = some c := List.mk_mem_zipIdx_iff_getElem?.mp inZip
    exact eq ▸ ⟨c, lookup, kept⟩
  · intro h
    obtain ⟨c, lookup, kept⟩ := h
    have inZip : (c, i) ∈ candidates.zipIdx := List.mk_mem_zipIdx_iff_getElem?.mpr lookup
    exact ⟨c, i, ⟨inZip, kept⟩, rfl⟩

theorem survivorIndices_complete (candidates : List ShadowCandidate) (i : Nat) (c : ShadowCandidate)
    (lookup : candidates[i]? = some c) (kept : keep candidates c = true) :
    i ∈ survivorIndices candidates :=
  (mem_survivorIndices_iff candidates i).mpr ⟨c, lookup, kept⟩

/-- Index order is preserved and strictly ascending: the indices form a
    sublist of `range length`, which is strictly increasing. -/
theorem survivorIndices_sublist_range (candidates : List ShadowCandidate) :
    List.Sublist (survivorIndices candidates) (List.range candidates.length) := by
  unfold survivorIndices
  have sub : List.Sublist (candidates.zipIdx.filter fun pair => keep candidates pair.1) candidates.zipIdx :=
    List.filter_sublist
  have mapped := sub.map Prod.snd
  simpa [List.range_eq_range'] using mapped

theorem survivorIndices_strictlyAscending (candidates : List ShadowCandidate) :
    List.Pairwise (· < ·) (survivorIndices candidates) :=
  List.pairwise_lt_range.sublist (survivorIndices_sublist_range candidates)

/-- Applying the survivor indices pointwise reproduces the value-level
    filter exactly, so the index transport cannot drift from the proved
    filtering rule. -/
theorem zipIdx_filtered_fst_eq_shadowFilter (candidates : List ShadowCandidate) :
    (candidates.zipIdx.filter (fun pair => keep candidates pair.1)).map Prod.fst =
      shadowFilter candidates := by
  unfold shadowFilter
  change (candidates.zipIdx.filter ((keep candidates) ∘ Prod.fst)).map Prod.fst =
    candidates.filter (keep candidates)
  rw [← List.filter_map]
  simp

end ParserProofs.ExtensionShadowFilter

set_option warningAsError true

/-!
# Implicit-member applicability probe argument classification

This module owns the deterministic choice of how the implicit-member
applicability probe obtains a non-lambda argument type. Swift remains
responsible for AST storage, type inference, diagnostic checkpoint/rollback,
and candidate mutation. The shapes transported across the bridge are syntactic
facts only; the policy that maps them to a type-acquisition method is defined
and proved here.
-/

namespace ParserProofs.ImplicitMemberProbe

inductive ExpressionKind where
  | other
  | intLiteral
  | longLiteral
  | uintLiteral
  | ulongLiteral
  | floatLiteral
  | doubleLiteral
  | charLiteral
  | nullLiteral
  | boolLiteral
  | stringLiteral
  | stringTemplate
  | nameRef
  | binary
  | unaryExpr
  deriving DecidableEq, Repr

inductive ProbeBinaryOperator where
  | notBinary
  | add
  | subtract
  | multiply
  | divide
  | modulo
  | equal
  | notEqual
  | identityEqual
  | notIdentityEqual
  | lessThan
  | lessOrEqual
  | greaterThan
  | greaterOrEqual
  | logicalAnd
  | logicalOr
  | elvis
  | rangeTo
  | rangeUntil
  | downTo
  | step
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | shl
  | shr
  | ushr
  deriving DecidableEq, Repr

inductive ProbeUnaryOperator where
  | notUnary
  | logicalNot
  | unaryPlus
  | unaryMinus
  deriving DecidableEq, Repr

inductive AcquisitionMethod where
  | unavailable
  | inferLiteral
  | inferNameRefThenCompanion
  | stringType
  | booleanType
  | inferSignedIntegerUnary
  deriving DecidableEq, Repr

structure ArgumentShape where
  expressionKind : ExpressionKind
  binaryOperator : ProbeBinaryOperator
  unaryOperator : ProbeUnaryOperator
  unaryOperandKind : ExpressionKind
  deriving DecidableEq, Repr

def isDirectLiteralKind : ExpressionKind → Bool
  | .intLiteral | .longLiteral | .uintLiteral | .ulongLiteral
  | .floatLiteral | .doubleLiteral | .charLiteral | .nullLiteral
  | .boolLiteral | .stringLiteral => true
  | _ => false

def isBooleanBinaryOperator : ProbeBinaryOperator → Bool
  | .equal | .notEqual | .identityEqual | .notIdentityEqual
  | .lessThan | .lessOrEqual | .greaterThan | .greaterOrEqual
  | .logicalAnd | .logicalOr => true
  | _ => false

def isSignedUnaryOperator : ProbeUnaryOperator → Bool
  | .unaryPlus | .unaryMinus => true
  | _ => false

def acquisitionMethod (shape : ArgumentShape) : AcquisitionMethod :=
  if isDirectLiteralKind shape.expressionKind then
    .inferLiteral
  else
    match shape.expressionKind with
    | .nameRef => .inferNameRefThenCompanion
    | .stringTemplate => .stringType
    | .binary =>
        if isBooleanBinaryOperator shape.binaryOperator then
          .booleanType
        else
          .unavailable
    | .unaryExpr =>
        if isSignedUnaryOperator shape.unaryOperator &&
            shape.unaryOperandKind == .intLiteral then
          .inferSignedIntegerUnary
        else
          .unavailable
    | _ => .unavailable

/-- The batch contract is deliberately recursive rather than a direct `map`
application so the input-order preservation theorem below has content. -/
def methodsForShapes : List ArgumentShape → List AcquisitionMethod
  | [] => []
  | shape :: rest => acquisitionMethod shape :: methodsForShapes rest

def expressionKindToUInt64 : ExpressionKind → UInt64
  | .other => 0
  | .intLiteral => 1
  | .longLiteral => 2
  | .uintLiteral => 3
  | .ulongLiteral => 4
  | .floatLiteral => 5
  | .doubleLiteral => 6
  | .charLiteral => 7
  | .nullLiteral => 8
  | .boolLiteral => 9
  | .stringLiteral => 10
  | .stringTemplate => 11
  | .nameRef => 12
  | .binary => 13
  | .unaryExpr => 14

def expressionKindFromUInt64 (tag : UInt64) : ExpressionKind :=
  match tag.toNat with
  | 1 => .intLiteral
  | 2 => .longLiteral
  | 3 => .uintLiteral
  | 4 => .ulongLiteral
  | 5 => .floatLiteral
  | 6 => .doubleLiteral
  | 7 => .charLiteral
  | 8 => .nullLiteral
  | 9 => .boolLiteral
  | 10 => .stringLiteral
  | 11 => .stringTemplate
  | 12 => .nameRef
  | 13 => .binary
  | 14 => .unaryExpr
  | _ => .other

def binaryOperatorToUInt64 : ProbeBinaryOperator → UInt64
  | .notBinary => 0
  | .add => 1
  | .subtract => 2
  | .multiply => 3
  | .divide => 4
  | .modulo => 5
  | .equal => 6
  | .notEqual => 7
  | .identityEqual => 8
  | .notIdentityEqual => 9
  | .lessThan => 10
  | .lessOrEqual => 11
  | .greaterThan => 12
  | .greaterOrEqual => 13
  | .logicalAnd => 14
  | .logicalOr => 15
  | .elvis => 16
  | .rangeTo => 17
  | .rangeUntil => 18
  | .downTo => 19
  | .step => 20
  | .bitwiseAnd => 21
  | .bitwiseOr => 22
  | .bitwiseXor => 23
  | .shl => 24
  | .shr => 25
  | .ushr => 26

def binaryOperatorFromUInt64 (tag : UInt64) : ProbeBinaryOperator :=
  match tag.toNat with
  | 1 => .add
  | 2 => .subtract
  | 3 => .multiply
  | 4 => .divide
  | 5 => .modulo
  | 6 => .equal
  | 7 => .notEqual
  | 8 => .identityEqual
  | 9 => .notIdentityEqual
  | 10 => .lessThan
  | 11 => .lessOrEqual
  | 12 => .greaterThan
  | 13 => .greaterOrEqual
  | 14 => .logicalAnd
  | 15 => .logicalOr
  | 16 => .elvis
  | 17 => .rangeTo
  | 18 => .rangeUntil
  | 19 => .downTo
  | 20 => .step
  | 21 => .bitwiseAnd
  | 22 => .bitwiseOr
  | 23 => .bitwiseXor
  | 24 => .shl
  | 25 => .shr
  | 26 => .ushr
  | _ => .notBinary

def unaryOperatorToUInt64 : ProbeUnaryOperator → UInt64
  | .notUnary => 0
  | .logicalNot => 1
  | .unaryPlus => 2
  | .unaryMinus => 3

def unaryOperatorFromUInt64 (tag : UInt64) : ProbeUnaryOperator :=
  match tag.toNat with
  | 1 => .logicalNot
  | 2 => .unaryPlus
  | 3 => .unaryMinus
  | _ => .notUnary

def acquisitionMethodToUInt64 : AcquisitionMethod → UInt64
  | .unavailable => 0
  | .inferLiteral => 1
  | .inferNameRefThenCompanion => 2
  | .stringType => 3
  | .booleanType => 4
  | .inferSignedIntegerUnary => 5

theorem decode_encode_expression_kind (kind : ExpressionKind) :
    expressionKindFromUInt64 (expressionKindToUInt64 kind) = kind := by
  cases kind <;> native_decide

theorem decode_encode_binary_operator (operator : ProbeBinaryOperator) :
    binaryOperatorFromUInt64 (binaryOperatorToUInt64 operator) = operator := by
  cases operator <;> native_decide

theorem decode_encode_unary_operator (operator : ProbeUnaryOperator) :
    unaryOperatorFromUInt64 (unaryOperatorToUInt64 operator) = operator := by
  cases operator <;> native_decide

theorem direct_literal_infers_expression (shape : ArgumentShape)
    (literal : isDirectLiteralKind shape.expressionKind = true) :
    acquisitionMethod shape = .inferLiteral := by
  simp [acquisitionMethod, literal]

theorem name_ref_infers_then_companion_retypes
    (binaryOperator : ProbeBinaryOperator) (unaryOperator : ProbeUnaryOperator)
    (unaryOperandKind : ExpressionKind) :
    acquisitionMethod ⟨.nameRef, binaryOperator, unaryOperator, unaryOperandKind⟩ =
      .inferNameRefThenCompanion := rfl

theorem string_template_uses_string_type
    (binaryOperator : ProbeBinaryOperator) (unaryOperator : ProbeUnaryOperator)
    (unaryOperandKind : ExpressionKind) :
    acquisitionMethod ⟨.stringTemplate, binaryOperator, unaryOperator, unaryOperandKind⟩ =
      .stringType := rfl

theorem boolean_binary_uses_boolean_type (operator : ProbeBinaryOperator)
    (unaryOperator : ProbeUnaryOperator) (unaryOperandKind : ExpressionKind)
    (booleanOperator : isBooleanBinaryOperator operator = true) :
    acquisitionMethod ⟨.binary, operator, unaryOperator, unaryOperandKind⟩ = .booleanType := by
  simp [acquisitionMethod, isDirectLiteralKind, booleanOperator]

theorem non_boolean_binary_has_no_probe_type (operator : ProbeBinaryOperator)
    (unaryOperator : ProbeUnaryOperator) (unaryOperandKind : ExpressionKind)
    (booleanOperator : isBooleanBinaryOperator operator = false) :
    acquisitionMethod ⟨.binary, operator, unaryOperator, unaryOperandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, booleanOperator]

theorem signed_integer_unary_infers_expression (operator : ProbeUnaryOperator)
    (binaryOperator : ProbeBinaryOperator)
    (signed : isSignedUnaryOperator operator = true) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, operator, .intLiteral⟩ =
      .inferSignedIntegerUnary := by
  simp [acquisitionMethod, isDirectLiteralKind, signed]

theorem non_int_signed_unary_has_no_probe_type (operator : ProbeUnaryOperator)
    (binaryOperator : ProbeBinaryOperator) (operandKind : ExpressionKind)
    (signed : isSignedUnaryOperator operator = true)
    (notInt : operandKind ≠ .intLiteral) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, operator, operandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, signed, notInt]

theorem unary_not_has_no_probe_type (binaryOperator : ProbeBinaryOperator)
    (operandKind : ExpressionKind) :
    acquisitionMethod ⟨.unaryExpr, binaryOperator, .logicalNot, operandKind⟩ = .unavailable := by
  simp [acquisitionMethod, isDirectLiteralKind, isSignedUnaryOperator]

theorem batch_methods_are_per_shape_in_input_order (shapes : List ArgumentShape) :
    methodsForShapes shapes = shapes.map acquisitionMethod := by
  induction shapes with
  | nil => rfl
  | cons shape rest inductionHypothesis =>
      simp [methodsForShapes, inductionHypothesis]

theorem batch_methods_preserve_length (shapes : List ArgumentShape) :
    (methodsForShapes shapes).length = shapes.length := by
  rw [batch_methods_are_per_shape_in_input_order, List.length_map]

theorem boolean_binary_operator_set_instance :
    isBooleanBinaryOperator .equal = true ∧
      isBooleanBinaryOperator .notEqual = true ∧
      isBooleanBinaryOperator .identityEqual = true ∧
      isBooleanBinaryOperator .notIdentityEqual = true ∧
      isBooleanBinaryOperator .lessThan = true ∧
      isBooleanBinaryOperator .lessOrEqual = true ∧
      isBooleanBinaryOperator .greaterThan = true ∧
      isBooleanBinaryOperator .greaterOrEqual = true ∧
      isBooleanBinaryOperator .logicalAnd = true ∧
      isBooleanBinaryOperator .logicalOr = true ∧
      isBooleanBinaryOperator .add = false ∧
      isBooleanBinaryOperator .elvis = false := by
  native_decide

end ParserProofs.ImplicitMemberProbe

set_option warningAsError true

namespace ParserProofs.ImplicitPropertyReceiver

inductive Candidate where
  | backingFieldOwner
  | extensionReceiver
  | nominalOwner
  | capturedOwner
  | capturedSubtype
  | objectLiteralCapture
  | inheritedCompanion
  | activeReceiver
  deriving DecidableEq

def precedence : List Candidate :=
  [.backingFieldOwner, .extensionReceiver, .nominalOwner, .capturedOwner, .capturedSubtype,
    .objectLiteralCapture, .inheritedCompanion, .activeReceiver]

def select [Monad m] (available : Candidate → m Bool) : m (Option Candidate) :=
  precedence.findM? available

theorem backingFieldOwnerStopsLookup (other : Candidate → Bool) :
    (select (m := StateM (List Candidate)) fun candidate => do
      modify (· ++ [candidate])
      return match candidate with
        | .backingFieldOwner => true
        | candidate => other candidate).run [] =
      (some .backingFieldOwner, [.backingFieldOwner]) := by
  rfl

end ParserProofs.ImplicitPropertyReceiver

namespace ParserProofs.IndexedOperatorExtension

inductive Tier where
  | local | member | scoped | synthetic | bundled
  deriving DecidableEq

def firstTier (nonempty : Tier → Bool) : Option Tier :=
  [.local, .member, .scoped, .synthetic, .bundled].find? nonempty

def firstMemberGroup (nonempty : Nat → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | remaining + 1 =>
    if nonempty index then some index else firstMemberGroup nonempty (index + 1) remaining

inductive CandidateKind where
  | ordinary | member | synthetic
  deriving DecidableEq

inductive CandidateFact where
  | isOperatorFunction | hasMemberOwner | isSynthetic | isImported | hasPropertyParent
  | declaresReceiver | isHidden | isAccessible | isReplacedExpect | receiverMatches
  | isDslBlocked | isViable

def eligible (kind : CandidateKind) (hasCall : Bool) (query : CandidateFact → Bool) : Bool :=
  (kind != .synthetic ||
    (query .isSynthetic && !query .isImported && !query .hasPropertyParent)) &&
  query .isOperatorFunction &&
  (kind != .member || query .hasMemberOwner) &&
  query .declaresReceiver && !query .isHidden && query .isAccessible && !query .isReplacedExpect &&
  query .receiverMatches &&
  (kind != .member || !query .isDslBlocked) &&
  (kind == .member || !hasCall || query .isViable)

theorem local_precedes_all (nonempty : Tier → Bool) (h : nonempty .local = true) :
    firstTier nonempty = some .local := by
  simp [firstTier, List.find?, h]

theorem member_precedes_fallbacks (nonempty : Tier → Bool)
    (localEmpty : nonempty .local = false) (member : nonempty .member = true) :
    firstTier nonempty = some .member := by
  simp [firstTier, List.find?, localEmpty, member]

theorem bundled_requires_empty_higher_tiers (nonempty : Tier → Bool) :
    firstTier nonempty = some .bundled ↔
      nonempty .local = false ∧ nonempty .member = false ∧ nonempty .scoped = false ∧
      nonempty .synthetic = false ∧ nonempty .bundled = true := by
  cases hl : nonempty .local <;> cases hm : nonempty .member <;>
    cases hc : nonempty .scoped <;> cases hs : nonempty .synthetic <;>
    cases hb : nonempty .bundled <;> simp [firstTier, List.find?, hl, hm, hc, hs, hb]

theorem first_viable_member_group (nonempty : Nat → Bool) (index remaining : Nat)
    (h : nonempty index = true) :
    firstMemberGroup nonempty index (remaining + 1) = some index := by
  simp [firstMemberGroup, h]

theorem skip_empty_member_group (nonempty : Nat → Bool) (index remaining : Nat)
    (h : nonempty index = false) :
    firstMemberGroup nonempty index (remaining + 1) =
      firstMemberGroup nonempty (index + 1) remaining := by
  simp [firstMemberGroup, h]

theorem reject_dsl_blocked_member (hasCall : Bool) (query : CandidateFact → Bool)
    (h : query .isDslBlocked = true) : eligible .member hasCall query = false := by
  simp [eligible, h]

theorem reject_imported_synthetic (hasCall : Bool) (query : CandidateFact → Bool)
    (h : query .isImported = true) : eligible .synthetic hasCall query = false := by
  simp [eligible, h]

theorem reject_nonviable_ordinary_call (query : CandidateFact → Bool)
    (h : query .isViable = false) : eligible .ordinary true query = false := by
  simp [eligible, h]

theorem member_eligibility_independent_of_call (hasCall : Bool) (query : CandidateFact → Bool) :
    eligible .member hasCall query = eligible .member false query := by
  simp [eligible]

end ParserProofs.IndexedOperatorExtension

namespace ParserProofs.LocalOperatorExtension

inductive CandidateFact where
  | hasLocalBinding
  | hasSymbol
  | isFunction
  | isLocalFunction
  | isOperatorFunction
  | hasSignature
  | hasDeclaredReceiver
  | declaresExtensionReceiver
  | isHidden
  | isAccessible
  | isReplacedExpect
  | receiverMatches
  | isViable
  deriving DecidableEq

def eligible (hasCall : Bool) (query : CandidateFact → Bool) : Bool :=
  if !(query .hasLocalBinding) then false
  else if !(query .hasSymbol) then false
  else if !(query .isFunction) then false
  else if !(query .isLocalFunction) then false
  else if !(query .isOperatorFunction) then false
  else if !(query .hasSignature) then false
  else if !(query .hasDeclaredReceiver) then false
  else if !(query .declaresExtensionReceiver) then false
  else if query .isHidden then false
  else if !(query .isAccessible) then false
  else if query .isReplacedExpect then false
  else if !(query .receiverMatches) then false
  else if hasCall then query .isViable
  else true

def passingCheapQuery (viable : Bool) : CandidateFact → Bool
  | .isHidden => false
  | .isReplacedExpect => false
  | .isViable => viable
  | _ => true

def scanFrom (hasCall : Bool) (query : Nat → CandidateFact → Bool) (index : Nat) : Nat → List Nat
  | 0 => []
  | remaining + 1 =>
    if eligible hasCall (query index) then
      index :: scanFrom hasCall query (index + 1) remaining
    else
      scanFrom hasCall query (index + 1) remaining

def select (receiverIsError : Bool) (candidateCount : Nat) (hasCall : Bool)
    (query : Nat → CandidateFact → Bool) : List Nat :=
  if receiverIsError then [] else scanFrom hasCall query 0 candidateCount

theorem error_receiver_selects_no_candidates (candidateCount : Nat) (hasCall : Bool)
    (query : Nat → CandidateFact → Bool) :
    select true candidateCount hasCall query = [] := by
  rfl

theorem no_call_viability_irrelevant (query : CandidateFact → Bool) (viable : Bool) :
    eligible false (fun fact => if fact = .isViable then viable else query fact) =
      eligible false query := by
  simp [eligible]

theorem nonviable_candidate_is_rejected_with_call :
    eligible true (passingCheapQuery false) = false := by
  native_decide

theorem viable_candidate_is_accepted_with_call :
    eligible true (passingCheapQuery true) = true := by
  native_decide

theorem cheap_candidate_is_accepted_without_call :
    eligible false (passingCheapQuery false) = true := by
  native_decide

theorem scan_skips_ineligible_candidate (hasCall : Bool) (query : Nat → CandidateFact → Bool)
    (index remaining : Nat) (rejected : eligible hasCall (query index) = false) :
    scanFrom hasCall query index (remaining + 1) =
      scanFrom hasCall query (index + 1) remaining := by
  simp [scanFrom, rejected]

theorem scan_keeps_eligible_candidate_first (hasCall : Bool) (query : Nat → CandidateFact → Bool)
    (index remaining : Nat) (accepted : eligible hasCall (query index) = true) :
    scanFrom hasCall query index (remaining + 1) =
      index :: scanFrom hasCall query (index + 1) remaining := by
  simp [scanFrom, accepted]

end ParserProofs.LocalOperatorExtension

namespace ParserProofs.RangeSourceMemberResolution

inductive ReceiverKind where
  | intRange | longRange | charRange | uintRange | ulongRange
  | intProgression | longProgression | charProgression | uintProgression | ulongProgression
  | iterable | list | set | collection | map | sequence | string | charSequence
  deriving DecidableEq, Repr

inductive PrimitiveType where
  | none | int | long | uint | ulong
  deriving DecidableEq, Repr

def encodeReceiverKind : ReceiverKind → UInt8
  | .intRange => 1
  | .longRange => 2
  | .charRange => 3
  | .uintRange => 4
  | .ulongRange => 5
  | .intProgression => 6
  | .longProgression => 7
  | .charProgression => 8
  | .uintProgression => 9
  | .ulongProgression => 10
  | .iterable => 11
  | .list => 12
  | .set => 13
  | .collection => 14
  | .map => 15
  | .sequence => 16
  | .string => 17
  | .charSequence => 18

def decodeReceiverKind : UInt8 → Option ReceiverKind
  | 1 => some .intRange
  | 2 => some .longRange
  | 3 => some .charRange
  | 4 => some .uintRange
  | 5 => some .ulongRange
  | 6 => some .intProgression
  | 7 => some .longProgression
  | 8 => some .charProgression
  | 9 => some .uintProgression
  | 10 => some .ulongProgression
  | 11 => some .iterable
  | 12 => some .list
  | 13 => some .set
  | 14 => some .collection
  | 15 => some .map
  | 16 => some .sequence
  | 17 => some .string
  | 18 => some .charSequence
  | _ => none

def decodePrimitiveType : UInt8 → PrimitiveType
  | 1 => .int
  | 2 => .long
  | 3 => .uint
  | 4 => .ulong
  | _ => .none

def markerKind
    (hasClassType : Bool)
    (nominalKind : Option ReceiverKind)
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) : Option ReceiverKind :=
  if hasClassType then
    nominalKind
  else if !(isRangeExpr || allowSyntacticRangeExpression) then
    none
  else if isFloatingPointRangeExpr then
    none
  else if isCharRangeExpr then
    some .charRange
  else if isULongRangeExpr || primitiveType == .ulong then
    some .ulongRange
  else if isUIntRangeExpr || primitiveType == .uint then
    some .uintRange
  else if primitiveType == .long then
    some .longRange
  else if primitiveType == .int then
    some .intRange
  else
    none

def memberCallReceiverKind (kind : Option ReceiverKind) (isDownTo : Bool) : Option ReceiverKind :=
  if !isDownTo then kind else
    match kind with
    | some .intRange => some .intProgression
    | some .longRange => some .longProgression
    | some .charRange => some .charProgression
    | some .uintRange => some .uintProgression
    | some .ulongRange => some .ulongProgression
    | _ => kind

def isRangeBoxKind : ReceiverKind → Bool
  | .intRange | .longRange | .charRange | .uintRange | .ulongRange
  | .intProgression | .longProgression | .charProgression | .uintProgression | .ulongProgression => true
  | _ => false

def lookupTypeKind (kind : Option ReceiverKind) : Option ReceiverKind :=
  match kind with
  | some receiverKind =>
    if isRangeBoxKind receiverKind then some receiverKind else none
  | none => none


theorem decode_encode_receiver_kind (kind : ReceiverKind) :
    decodeReceiverKind (encodeReceiverKind kind) = some kind := by
  cases kind <;> rfl

theorem class_type_uses_nominal_kind_first
    (nominalKind : Option ReceiverKind)
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) :
    markerKind true nominalKind isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr
      isCharRangeExpr isULongRangeExpr isUIntRangeExpr primitiveType = nominalKind := rfl

theorem user_defined_class_disables_syntactic_fallback
    (isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr : Bool)
    (isCharRangeExpr isULongRangeExpr isUIntRangeExpr : Bool)
    (primitiveType : PrimitiveType) :
    markerKind true none isRangeExpr allowSyntacticRangeExpression isFloatingPointRangeExpr
      isCharRangeExpr isULongRangeExpr isUIntRangeExpr primitiveType = none := rfl

theorem scalar_fallback_requires_range_evidence (primitiveType : PrimitiveType) :
    markerKind false none false false false false false false primitiveType = none ∧
    markerKind false none false true false false false false primitiveType =
      markerKind false none true false false false false false primitiveType := by
  cases primitiveType <;> native_decide

theorem floating_point_scalar_fallback_is_rejected (primitiveType : PrimitiveType) :
    markerKind false none true false true false false false primitiveType = none := by
  cases primitiveType <;> native_decide

theorem unsigned_markers_precede_signed_primitive_types :
    markerKind false none true false false false true false .int = some .ulongRange ∧
    markerKind false none true false false false false true .long = some .uintRange := by
  native_decide

theorem signed_primitive_fallback_order :
    markerKind false none true false false false false false .long = some .longRange ∧
    markerKind false none true false false false false false .int = some .intRange := by
  native_decide

theorem downTo_maps_ranges_to_progressions :
    memberCallReceiverKind (some .intRange) true = some .intProgression ∧
    memberCallReceiverKind (some .longRange) true = some .longProgression ∧
    memberCallReceiverKind (some .charRange) true = some .charProgression ∧
    memberCallReceiverKind (some .uintRange) true = some .uintProgression ∧
    memberCallReceiverKind (some .ulongRange) true = some .ulongProgression := by
  native_decide

theorem downTo_leaves_progressions_and_absent_kinds_unchanged :
    memberCallReceiverKind (some .intProgression) true = some .intProgression ∧
    memberCallReceiverKind none true = none ∧
    memberCallReceiverKind (some .intRange) false = some .intRange := by
  native_decide

theorem lookup_type_accepts_range_boxes_and_rejects_collection_kinds :
    lookupTypeKind (some .intRange) = some .intRange ∧
    lookupTypeKind (some .ulongProgression) = some .ulongProgression ∧
    lookupTypeKind (some .iterable) = none ∧
    lookupTypeKind (some .list) = none ∧
    lookupTypeKind none = none := by
  native_decide

end ParserProofs.RangeSourceMemberResolution

set_option warningAsError true

namespace ParserProofs

inductive FlatMapFamily where
  | sequence
  | iterable
  deriving DecidableEq, Repr

structure FlatMapCandidate where
  isFunction : Bool
  isSourceBacked : Bool
  hasSignature : Bool
  parameterCount : Nat
  hasReceiver : Bool
  receiverIsIterable : Bool
  hasTransformFunction : Bool
  transformReturnsSequence : Bool
  deriving DecidableEq, Repr

def candidateIsEligible (family : FlatMapFamily) (candidate : FlatMapCandidate) : Bool :=
  candidate.isFunction
    && candidate.isSourceBacked
    && candidate.hasSignature
    && candidate.parameterCount == 1
    && candidate.hasReceiver
    && (match family with
      | .sequence => true
      | .iterable => candidate.receiverIsIterable)

def candidateMatchesTransform (family : FlatMapFamily) (lambdaReturnsSequence : Bool)
    (candidate : FlatMapCandidate) : Bool :=
  candidateIsEligible family candidate
    && candidate.hasTransformFunction
    && candidate.transformReturnsSequence == lambdaReturnsSequence

def firstCandidateIndex (predicate : FlatMapCandidate → Bool) :
    List FlatMapCandidate → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
      if predicate candidate then some index else firstCandidateIndex predicate rest (index + 1)

def selectSourceBackedFlatMapOverload (family : FlatMapFamily) (lambdaReturnsSequence : Bool)
    (candidates : List FlatMapCandidate) : Option Nat :=
  match firstCandidateIndex (candidateMatchesTransform family lambdaReturnsSequence) candidates 0 with
  | some index => some index
  | none => firstCandidateIndex (candidateIsEligible family) candidates 0


end ParserProofs
