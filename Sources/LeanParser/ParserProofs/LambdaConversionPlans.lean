import Std.Data.HashMap
import Init.Data.List.Lemmas

section

/- Original module: LambdaCapturePlans. -/

section

/-
Capture-prefix eligibility for closure conversion of ordinary KIR lambdas.
-/
namespace ParserProofs.ClosureLambdaCapturePrefix

structure Candidate where
  lambdaExprID : Int
  parameterSymbols : List UInt64
  callSiteArities : List Nat

private def signedWord (word : UInt64) : Int :=
  let value := word.toNat
  if value < 9223372036854775808 then
    Int.ofNat value
  else
    Int.ofNat value - Int.ofNat 18446744073709551616

private def signedSymbol (word : UInt64) : Int :=
  let value := word.toNat % 4294967296
  if value < 2147483648 then
    Int.ofNat value
  else
    Int.ofNat value - Int.ofNat 4294967296

def captureSymbolThreshold (lambdaExprID : Int) : Int :=
  -1500000 - lambdaExprID * 256

def isCaptureParamSymbol (lambdaExprID : Int) (symbol : UInt64) : Bool :=
  signedSymbol symbol < captureSymbolThreshold lambdaExprID

def capturePrefixCount (lambdaExprID : Int) : List UInt64 → Nat
  | [] => 0
  | symbol :: rest =>
      if isCaptureParamSymbol lambdaExprID symbol then
        1 + capturePrefixCount lambdaExprID rest
      else
        0

theorem capturePrefixCount_le_size (lambdaExprID : Int) (symbols : List UInt64) :
    capturePrefixCount lambdaExprID symbols ≤ symbols.length := by
  induction symbols with
  | nil => simp [capturePrefixCount]
  | cons symbol rest ih =>
      by_cases capture : isCaptureParamSymbol lambdaExprID symbol
      · simp only [capturePrefixCount, capture, ite_true, List.length_cons]
        omega
      · simp [capturePrefixCount, capture]

private def candidateCaptureCount (candidate : Candidate) : Nat :=
  let captureCount := capturePrefixCount candidate.lambdaExprID candidate.parameterSymbols
  let valueParamCount := candidate.parameterSymbols.length - captureCount
  if captureCount > 0 && valueParamCount > 0 && candidate.callSiteArities.contains candidate.parameterSymbols.length then
    captureCount
  else
    0

private def decodeCandidates (words : Array UInt64) : Option (Array Candidate) := Id.run do
  let some countWord := words[0]? | return none
  let count := countWord.toNat
  if count > words.size then return none
  let mut candidates := #[]
  let mut cursor := 1
  for _ in [0:count] do
    if cursor + 3 > words.size then return none
    let lambdaExprID := signedWord (words.getD cursor 0)
    let parameterCount := (words.getD (cursor + 1) 0).toNat
    cursor := cursor + 2
    if parameterCount > words.size - cursor then return none
    let parameterSymbols := (List.range parameterCount).map fun index => words.getD (cursor + index) 0
    cursor := cursor + parameterCount
    if cursor >= words.size then return none
    let arityCount := (words.getD cursor 0).toNat
    cursor := cursor + 1
    if arityCount > words.size - cursor then return none
    let callSiteArities := (List.range arityCount).map fun index => (words.getD (cursor + index) 0).toNat
    cursor := cursor + arityCount
    candidates := candidates.push ⟨lambdaExprID, parameterSymbols, callSiteArities⟩
  if cursor != words.size then return none
  return some candidates

/-- Return a capture count only when the captures form a prefix, the lambda
    has at least one value parameter, and an actual call uses the full KIR
    parameter arity. A zero result means closure conversion must skip it. -/
def plan (words : Array UInt64) : Option (Array UInt64) := do
  let candidates ← decodeCandidates words
  return candidates.map fun candidate => UInt64.ofNat (candidateCaptureCount candidate)

end ParserProofs.ClosureLambdaCapturePrefix

end

section

namespace ParserProofs.LambdaCaptureEligibility

inductive Decision where
  | reject
  | capture
  | sameOwnerReceiver
  | enclosingInnerInstance
  | semanticSymbol
  | reifiedToken
  | contractInitialization
  deriving DecidableEq

inductive SymbolKind where
  | missing
  | ordinary
  | reifiedTypeParameter
  deriving DecidableEq

structure ScopeFacts where
  candidate : UInt32
  ownReceiver : UInt32
  firstParameter : UInt32
  lastParameter : UInt32
  hasLocalValue : Bool
  hasDelegateStorage : Bool
  hasOuterReceiver : Bool
  hasActiveReceiver : Bool

def ScopeFacts.excludes (facts : ScopeFacts) : Bool :=
  facts.candidate == facts.ownReceiver ||
    (facts.lastParameter <= facts.candidate && facts.candidate <= facts.firstParameter)

def ScopeFacts.hasBoundCapture (facts : ScopeFacts) : Bool :=
  facts.hasLocalValue || facts.hasDelegateStorage || facts.hasOuterReceiver || facts.hasActiveReceiver

def fromScope (facts : ScopeFacts) : Decision :=
  if facts.excludes then .reject
  else if facts.hasBoundCapture then .capture
  else .sameOwnerReceiver

def fromSameOwnerReceiver (available : Bool) : Decision :=
  if available then .capture else .enclosingInnerInstance

def fromEnclosingInnerInstance (available : Bool) : Decision :=
  if available then .capture else .semanticSymbol

def fromSemanticSymbol : SymbolKind → Decision
  | .missing => .reject
  | .ordinary => .contractInitialization
  | .reifiedTypeParameter => .reifiedToken

theorem ownSymbolStopsBeforeLookups (facts : ScopeFacts) (h : facts.excludes = true) :
    fromScope facts = .reject := by simp [fromScope, h]

theorem liveBindingStopsBeforeOwnerLookups (facts : ScopeFacts)
    (allowed : facts.excludes = false) (bound : facts.hasBoundCapture = true) :
    fromScope facts = .capture := by simp [fromScope, allowed, bound]

theorem availableReceiverStopsBeforeInnerLookup :
    fromSameOwnerReceiver true = .capture := rfl

theorem enclosingFieldStopsBeforeSemanticLookup :
    fromEnclosingInnerInstance true = .capture := rfl

theorem reifiedSymbolUsesOnlyToken :
    fromSemanticSymbol .reifiedTypeParameter = .reifiedToken := rfl

end ParserProofs.LambdaCaptureEligibility

end

end

section

/- Original module: InlineLambdaLowering. -/

namespace ParserProofs

structure InlineLambdaCapturePlanInput where
  hasExpressionCaptureMap : Bool
  expressionCaptureCount : UInt64
  hasSymbolCaptureMap : Bool
  symbolCaptureCount : UInt64
  hasClosureParameter : Bool
  deriving DecidableEq, Repr

structure InlineLambdaCapturePlanResult where
  captureSource : UInt8
  captureCount : UInt64
  packEnvironment : Bool
  deriving DecidableEq, Repr

def expressionCaptureSource : UInt8 := 0
def symbolCaptureSource : UInt8 := 1
def noCaptureSource : UInt8 := 2

def inlineLambdaCapturePlan (input : InlineLambdaCapturePlanInput) : InlineLambdaCapturePlanResult :=
  if input.hasExpressionCaptureMap then
    ⟨expressionCaptureSource, input.expressionCaptureCount,
      input.hasClosureParameter && input.expressionCaptureCount >= 2⟩
  else if input.hasSymbolCaptureMap then
    ⟨symbolCaptureSource, input.symbolCaptureCount,
      input.hasClosureParameter && input.symbolCaptureCount >= 2⟩
  else
    ⟨noCaptureSource, 0, false⟩

theorem expression_capture_map_has_priority (input : InlineLambdaCapturePlanInput)
    (h : input.hasExpressionCaptureMap = true) :
    (inlineLambdaCapturePlan input).captureSource = expressionCaptureSource := by
  simp [inlineLambdaCapturePlan, h]

theorem symbol_capture_map_is_fallback (input : InlineLambdaCapturePlanInput)
    (hExpression : input.hasExpressionCaptureMap = false)
    (hSymbol : input.hasSymbolCaptureMap = true) :
    (inlineLambdaCapturePlan input).captureSource = symbolCaptureSource := by
  simp [inlineLambdaCapturePlan, hExpression, hSymbol]

theorem missing_capture_maps_select_none (input : InlineLambdaCapturePlanInput)
    (hExpression : input.hasExpressionCaptureMap = false)
    (hSymbol : input.hasSymbolCaptureMap = false) :
    inlineLambdaCapturePlan input = ⟨noCaptureSource, 0, false⟩ := by
  simp [inlineLambdaCapturePlan, hExpression, hSymbol]

theorem closure_parameter_is_required_for_packing (input : InlineLambdaCapturePlanInput)
    (h : input.hasClosureParameter = false) :
    (inlineLambdaCapturePlan input).packEnvironment = false := by
  have hClosure := h
  cases input with
  | mk hasExpressionCaptureMap expressionCaptureCount hasSymbolCaptureMap symbolCaptureCount hasClosureParameter =>
    cases hasExpressionCaptureMap <;> cases hasSymbolCaptureMap <;> cases hasClosureParameter <;>
      simp_all [inlineLambdaCapturePlan]

end ParserProofs

section
set_option warningAsError true

namespace ParserProofs.InlineLambdaResolution

structure Producer where
  calleeNameBytes : List UInt8
  argumentSymbol : Option Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

structure Resolution where
  symbol : Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

def bytesStartWith : List UInt8 → List UInt8 → Bool
  | _, [] => true
  | [], _ :: _ => false
  | actual :: rest, expected :: expectedRest => actual == expected && bytesStartWith rest expectedRest

def isFactoryName (name : List UInt8) : Bool :=
  bytesStartWith name "kk_function_create".toUTF8.data.toList
    || name == "kk_suspend_function_create".toUTF8.data.toList

def resolveProducer (functionSymbols : List Nat) (producer : Producer) : Option Resolution :=
  match producer.argumentSymbol with
  | some symbol =>
    if isFactoryName producer.calleeNameBytes then
      if symbol ∈ functionSymbols then some ⟨symbol, producer.captureArgument⟩ else none
    else none
  | none => none

def firstProducerResolution (functionSymbols : List Nat) : List Producer → Option Resolution
  | [] => none
  | producer :: rest =>
    match resolveProducer functionSymbols producer with
    | some resolution => some resolution
    | none => firstProducerResolution functionSymbols rest

def resolve (producerCount : Nat) (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) : Option Resolution :=
  if producerCount > 1 then none
  else
    match directSymbol with
    | some symbol =>
      if symbol ∈ functionSymbols then some ⟨symbol, none⟩
      else firstProducerResolution functionSymbols producers
    | none => firstProducerResolution functionSymbols producers

theorem multiple_producers_stay_dynamic (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) :
    resolve 2 directSymbol functionSymbols producers = none := by
  rfl

theorem direct_symbol_precedes_producers (symbol : Nat) (functionSymbols : List Nat)
    (producers : List Producer) (available : symbol ∈ functionSymbols) :
    resolve 1 (some symbol) functionSymbols producers = some ⟨symbol, none⟩ := by
  simp [resolve, available]

theorem first_matching_producer_wins (functionSymbols : List Nat) (producer : Producer)
    (rest : List Producer) (resolution : Resolution)
    (matched : resolveProducer functionSymbols producer = some resolution) :
    firstProducerResolution functionSymbols (producer :: rest) = some resolution := by
  simp [firstProducerResolution, matched]

end ParserProofs.InlineLambdaResolution

end

end

section

/- Original module: ErasedGenericReturnLambdaClaims. -/

set_option warningAsError true

namespace ParserProofs.ErasedGenericReturnLambdaClaims

structure Argument where
  expression : UInt64
  isLambdaLiteral : Bool
  hasFunctionType : Bool
  functionReturnType : UInt64
  deriving Repr, DecidableEq

structure Parameter where
  returnKind : UInt64
  returnType : UInt64
  returnSymbol : UInt64
  deriving Repr, DecidableEq

structure Call where
  arguments : Array Argument
  parameters : Array Parameter
  mappings : Array (UInt64 × UInt64)
  typeParameterSymbols : Array UInt64
  substitutedTypes : Array UInt64
  deriving Repr, DecidableEq

private def parameterIndex (symbols : Array UInt64) (symbol : UInt64) : Option Nat :=
  (List.range symbols.size).find? (fun index => symbols.getD index 0 == symbol)

def substitutedReturnType (call : Call) (argument : Argument) (parameter : Parameter) : UInt64 :=
  if call.substitutedTypes.size == call.typeParameterSymbols.size then
    match parameterIndex call.typeParameterSymbols parameter.returnSymbol with
    | some index => call.substitutedTypes.getD index parameter.returnType
    | none => if argument.hasFunctionType then argument.functionReturnType else parameter.returnType
  else if argument.hasFunctionType then argument.functionReturnType else parameter.returnType

private def parameterIndexMap (symbols : Array UInt64) : Std.HashMap UInt64 Nat := Id.run do
  let mut result : Std.HashMap UInt64 Nat := {}
  for index in [0:symbols.size] do
    let symbol := symbols.getD index 0
    if !result.contains symbol then
      result := result.insert symbol index
  return result

private def substitutedReturnTypeIndexed (indices : Std.HashMap UInt64 Nat)
    (call : Call) (argument : Argument) (parameter : Parameter) : UInt64 :=
  if call.substitutedTypes.size == call.typeParameterSymbols.size then
    match indices[parameter.returnSymbol]? with
    | some index => call.substitutedTypes.getD index parameter.returnType
    | none => if argument.hasFunctionType then argument.functionReturnType else parameter.returnType
  else if argument.hasFunctionType then argument.functionReturnType else parameter.returnType

def collectCall (call : Call) : Array UInt64 := Id.run do
  let indices := parameterIndexMap call.typeParameterSymbols
  let mut claims := #[]
  for mapping in call.mappings do
    if let some argument := call.arguments[mapping.1.toNat]? then
      if let some parameter := call.parameters[mapping.2.toNat]? then
        if argument.isLambdaLiteral && parameter.returnKind == 2 then
          claims := claims.push argument.expression
          claims := claims.push parameter.returnSymbol
          claims := claims.push (substitutedReturnTypeIndexed indices call argument parameter)
  return claims

private def takeWords (words : Array UInt64) (cursor count : Nat) : Option (Array UInt64 × Nat) :=
  if cursor > words.size || count > words.size - cursor then none
  else some (words.extract cursor (cursor + count), cursor + count)

private def decodeArguments (words : Array UInt64) : Option (Array Argument) := do
  if words.size % 4 != 0 then none
  let mut arguments := #[]
  for index in [0:words.size / 4] do
    let offset := index * 4
    let lambdaFlag := words.getD (offset + 1) 2
    let functionFlag := words.getD (offset + 2) 2
    if lambdaFlag > 1 || functionFlag > 1 then none
    arguments := arguments.push {
      expression := words.getD offset 0
      isLambdaLiteral := lambdaFlag == 1
      hasFunctionType := functionFlag == 1
      functionReturnType := words.getD (offset + 3) 0
    }
  return arguments

private def decodeParameters (words : Array UInt64) : Option (Array Parameter) := do
  if words.size % 3 != 0 then none
  let mut parameters := #[]
  for index in [0:words.size / 3] do
    let offset := index * 3
    let returnKind := words.getD offset 3
    if returnKind > 2 then none
    parameters := parameters.push {
      returnKind := returnKind
      returnType := words.getD (offset + 1) 0
      returnSymbol := words.getD (offset + 2) 0
    }
  return parameters

private def decodeMappings (words : Array UInt64) : Option (Array (UInt64 × UInt64)) := do
  if words.size % 2 != 0 then none
  let mut mappings := #[]
  for index in [0:words.size / 2] do
    mappings := mappings.push (words.getD (index * 2) 0, words.getD (index * 2 + 1) 0)
  return mappings

private def parseCall (words : Array UInt64) (cursor : Nat) : Option (Call × Nat) := do
  let some argumentCount := words[cursor]?.map UInt64.toNat | none
  let some parameterCount := words[cursor + 1]?.map UInt64.toNat | none
  let some mappingCount := words[cursor + 2]?.map UInt64.toNat | none
  let some typeParameterCount := words[cursor + 3]?.map UInt64.toNat | none
  let some substitutedCount := words[cursor + 4]?.map UInt64.toNat | none
  let mut next := cursor + 5
  let (argumentWords, argumentEnd) ← takeWords words next (argumentCount * 4)
  next := argumentEnd
  let (parameterWords, parameterEnd) ← takeWords words next (parameterCount * 3)
  next := parameterEnd
  let (mappingWords, mappingEnd) ← takeWords words next (mappingCount * 2)
  next := mappingEnd
  let (typeParameterSymbols, typeParameterEnd) ← takeWords words next typeParameterCount
  next := typeParameterEnd
  let (substitutedTypes, substitutedEnd) ← takeWords words next substitutedCount
  next := substitutedEnd
  let arguments ← decodeArguments argumentWords
  let parameters ← decodeParameters parameterWords
  let mappings ← decodeMappings mappingWords
  return ({ arguments, parameters, mappings, typeParameterSymbols, substitutedTypes }, next)

private def parseCalls (words : Array UInt64) : Option (Array Call) := do
  if words.isEmpty then none
  let callCount := (words.getD 0 0).toNat
  if callCount > (words.size - 1) / 5 then none
  let mut calls := #[]
  let mut cursor := 1
  for _ in [0:callCount] do
    let (call, next) ← parseCall words cursor
    calls := calls.push call
    cursor := next
  if cursor != words.size then none
  return calls

def collectEncoded (words : Array UInt64) : Array UInt64 :=
  match parseCalls words with
  | none => #[UInt64.ofNat 18446744073709551615]
  | some calls => Id.run do
    let mut result := #[]
    for call in calls do
      for word in collectCall call do
        result := result.push word
    return result

private def namedCall : Call := {
  arguments := #[
    { expression := 100, isLambdaLiteral := true, hasFunctionType := true, functionReturnType := 900 },
    { expression := 101, isLambdaLiteral := false, hasFunctionType := false, functionReturnType := 0 }
  ]
  parameters := #[
    { returnKind := 1, returnType := 902, returnSymbol := 0 },
    { returnKind := 2, returnType := 903, returnSymbol := 11 }
  ]
  mappings := #[(0, 1), (1, 0)]
  typeParameterSymbols := #[5, 11]
  substitutedTypes := #[50, 77]
}

theorem named_argument_uses_parameter_mapping_and_type_argument :
    collectCall namedCall = #[100, 11, 77] := by
  have lookup : (parameterIndexMap #[5, 11])[(11 : UInt64)]? = some 1 := by
    have branch (m : Std.HashMap UInt64 Nat) (n : Nat) :
        (if !m.contains (#[5, 11].getD n 0) then
          (pure (.yield (m.insert (#[5, 11].getD n 0) n)) : Id (ForInStep (Std.HashMap UInt64 Nat)))
        else pure (.yield m)) =
        pure (.yield (if !m.contains (#[5, 11].getD n 0) then m.insert (#[5, 11].getD n 0) n else m)) := by
      split <;> rfl
    simp only [parameterIndexMap, branch, Std.Legacy.Range.forIn_eq_forIn_range',
      List.forIn_pure_yield_eq_foldl]
    simp [List.range', Std.HashMap.mem_insert]
  change #[100, 11, (match (parameterIndexMap #[5, 11])[(11 : UInt64)]? with
    | some index => (#[50, 77] : Array UInt64).getD index 903
    | none => 900)] = #[100, 11, 77]
  rw [lookup]
  decide +kernel

private def expressionFallbackCall : Call := {
  arguments := #[
    { expression := 200, isLambdaLiteral := true, hasFunctionType := true, functionReturnType := 201 }
  ]
  parameters := #[{ returnKind := 2, returnType := 902, returnSymbol := 30 }]
  mappings := #[(0, 0)]
  typeParameterSymbols := #[30]
  substitutedTypes := #[]
}

theorem lambda_function_return_is_the_fallback :
    collectCall expressionFallbackCall = #[200, 30, 201] := by decide +kernel

private def declaredFallbackCall : Call := {
  arguments := #[
    { expression := 300, isLambdaLiteral := true, hasFunctionType := false, functionReturnType := 0 }
  ]
  parameters := #[{ returnKind := 2, returnType := 904, returnSymbol := 31 }]
  mappings := #[(0, 0)]
  typeParameterSymbols := #[31]
  substitutedTypes := #[]
}

theorem declared_return_is_the_final_fallback :
    collectCall declaredFallbackCall = #[300, 31, 904] := by decide +kernel

end ParserProofs.ErasedGenericReturnLambdaClaims

end

section

/- Original module: FunctionShapeAdaptation. -/

section
namespace ParserProofs.FunctionValueSAMWrapper

inductive Plan where
  | noWrapper
  | direct
  | nullPreserving
  deriving DecidableEq

def plan (sourceCanBeNull targetCanBeNull hasInvoke : Bool) : Plan :=
  if !hasInvoke then .noWrapper
  else if !sourceCanBeNull then .direct
  else if targetCanBeNull then .nullPreserving
  else .noWrapper

theorem no_wrapper_iff (source target invoke : Bool) :
    plan source target invoke = .noWrapper ↔
      invoke = false ∨ (source = true ∧ target = false) := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem direct_iff (source target invoke : Bool) :
    plan source target invoke = .direct ↔ source = false ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

theorem null_preserving_iff (source target invoke : Bool) :
    plan source target invoke = .nullPreserving ↔
      source = true ∧ target = true ∧ invoke = true := by
  cases source <;> cases target <;> cases invoke <;> decide

end ParserProofs.FunctionValueSAMWrapper

end

section

namespace ParserProofs.SamFactoryRefinement

structure InputShape where
  params : List UInt64
  receiver : UInt64
  contextReceivers : List UInt64
  isSuspend : Bool
  deriving DecidableEq

structure Candidate where
  shape : InputShape
  annotated : Bool

def acceptsLambdaArity (lambdaParams functionParams : Nat) : Bool :=
  if lambdaParams == 0 then functionParams <= 1 else lambdaParams == functionParams

def allowsReturnTypeRefinement : List Candidate → Bool
  | [] => false
  | first :: rest =>
    (rest.all fun candidate => decide (candidate.shape = first.shape)) &&
      (first.annotated || rest.any Candidate.annotated)

theorem allowsReturnTypeRefinement_iff (first : Candidate) (rest : List Candidate) :
    allowsReturnTypeRefinement (first :: rest) = true ↔
      (∀ candidate ∈ rest, candidate.shape = first.shape) ∧
      (first.annotated = true ∨ ∃ candidate ∈ rest, candidate.annotated = true) := by
  simp [allowsReturnTypeRefinement, List.all_eq_true, List.any_eq_true]

end ParserProofs.SamFactoryRefinement

end

section
namespace ParserProofs.ContextualFunctionConversion

structure Plan where
  contextEnd : Nat
  paramsStart : Nat

def receiverWidth (hasReceiver : Bool) : Nat :=
  if hasReceiver then 1 else 0

def plan (sourceContexts : Nat) (sourceHasReceiver : Bool) (sourceParams targetContexts : Nat)
    (targetHasReceiver : Bool) (targetParams : Nat) : Option Plan :=
  let paramsStart := targetContexts + receiverWidth targetHasReceiver
  if sourceContexts = 0 ∧ sourceHasReceiver = false ∧ targetContexts > 0 ∧
      sourceParams = paramsStart + targetParams then
    some ⟨targetContexts, paramsStart⟩
  else
    none

theorem accepted_iff (sourceContexts : Nat) (sourceHasReceiver : Bool)
    (sourceParams targetContexts : Nat) (targetHasReceiver : Bool) (targetParams : Nat) :
    (plan sourceContexts sourceHasReceiver sourceParams targetContexts
      targetHasReceiver targetParams).isSome = true ↔
    sourceContexts = 0 ∧ sourceHasReceiver = false ∧ targetContexts > 0 ∧
      sourceParams = targetContexts + receiverWidth targetHasReceiver + targetParams := by
  dsimp only [plan]
  split <;> simp_all

theorem partition (sourceContexts : Nat) (sourceHasReceiver : Bool)
    (sourceParams targetContexts : Nat) (targetHasReceiver : Bool) (targetParams : Nat)
    (layout : Plan)
    (accepted : plan sourceContexts sourceHasReceiver sourceParams targetContexts
      targetHasReceiver targetParams = some layout) :
    layout.contextEnd = targetContexts ∧
      layout.paramsStart = layout.contextEnd + receiverWidth targetHasReceiver ∧
      sourceParams = layout.paramsStart + targetParams := by
  dsimp only [plan] at accepted
  split at accepted
  next eligibility =>
    cases accepted
    exact ⟨rfl, rfl, eligibility.2.2.2⟩
  next =>
    contradiction

end ParserProofs.ContextualFunctionConversion

end

end
