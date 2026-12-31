import ParserProofs.SemaReceiverExtension

set_option warningAsError true

/- Consolidated ReceiverExtension modules. Declarations remain in their original namespaces. -/

namespace ParserProofs.Runtime.ComponentOperatorExtensionFFI

open ParserProofs.ComponentOperatorExtension

@[extern "kswiftk_lean_component_extension_load_fallback"]
opaque loadFallback (context : USize) : IO USize

@[extern "kswiftk_lean_component_extension_read"]
opaque readWord (context index : USize) : IO UInt64

private def readCandidates (context count : USize) : IO (List Candidate) :=
  (List.range count.toNat).mapM fun index => do
    let word ← readWord context (USize.ofNat index)
    return {
      symbol := (word >>> 3).toUInt32
      isFunction := word &&& 1 != 0
      isOperator := word &&& 2 != 0
      receiverMatches := word &&& 4 != 0
    }

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord
@[export kswiftk_lean_component_extension_compute]
def compute (context scopedCount : USize) : IO UInt64 := do
  let winner ← select (readCandidates context scopedCount) (do
    let count ← loadFallback context
    readCandidates context count)
  return winner.elim 0 (fun symbol => symbol.toUInt64 + 1)

end ParserProofs.Runtime.ComponentOperatorExtensionFFI

/- Typed record for candidate selection in the definitely-null receiver probe.
The array input is a flat row encoding: [count, hasSymbol, accessible,
isPrivate, ...three words per candidate...]. Malformed encodings are invalid;
valid selections return zero-based accessible indexes in lookup order and a
one-based inaccessible-private index so zero can represent absence. -/

namespace ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  action : UInt64
  inaccessiblePrivateIndexPlusOne : UInt64
  accessibleIndexes : Array UInt64

private def inputAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decodeFacts (words : Array UInt64) : Option (List CandidateFact) :=
  if words.size == 0 then
    none
  else
    let count := (inputAt words 0).toNat
    if words.size != 1 + count * 3 then
      none
    else
      some ((List.range count).map fun row =>
        { hasSymbol := inputAt words (1 + row * 3 + 0) != 0
          accessible := inputAt words (1 + row * 3 + 1) != 0
          isPrivate := inputAt words (1 + row * 3 + 2) != 0 })

private def encodeSelection (selection : CandidateSelection) : Result :=
  { valid := true
    action := candidateActionToUInt64 selection.action
    inaccessiblePrivateIndexPlusOne :=
      match selection.inaccessiblePrivateIndex with
      | some index => UInt64.ofNat (index + 1)
      | none => 0
    accessibleIndexes := (selection.accessibleIndexes.map UInt64.ofNat).toArray }

-- @describe word ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection.run
def run (input : Input) : Result :=
  match decodeFacts input.words with
  | none => ⟨false, 0, 0, #[]⟩
  | some facts => encodeSelection (selectCandidateFacts facts)

end ParserProofs.Runtime.DefinitelyNullReceiverCandidateSelection

/- Typed record for the first definitely-null receiver gate. It uses only the
safe-call and `Nothing?` receiver facts available before declaration lookup;
the action numeric encoding is owned by
ParserProofs.DefinitelyNullReceiverMemberProbe. -/

namespace ParserProofs.Runtime.DefinitelyNullReceiverNullnessGate

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  safeCall : Bool
  lookupReceiverIsNullableNothing : Bool

structure Result where
  action : UInt64

-- @describe word ParserProofs.Runtime.DefinitelyNullReceiverNullnessGate.run
def run (input : Input) : Result :=
  ⟨nullnessGateActionToUInt64 (nullnessGate
    input.safeCall input.lookupReceiverIsNullableNothing)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverNullnessGate

/- Typed record for the second definitely-null receiver pre-lookup gate. Swift
queries the receiver's declared type only after the nullness gate permits it,
then returns that Boolean fact here for the final member-lookup decision. -/

namespace ParserProofs.Runtime.DefinitelyNullReceiverPreLookup

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  hasDeclaredType : Bool

structure Result where
  action : UInt64

-- @describe word ParserProofs.Runtime.DefinitelyNullReceiverPreLookup.run
def run (input : Input) : Result :=
  ⟨preLookupActionToUInt64 (declaredTypeGate input.hasDeclaredType)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverPreLookup

/- Typed record for mapping the resolver result of the definitely-null
receiver probe. Swift extracts the two semantic facts; Lean owns the
unsafe-call versus ordinary-fallback decision. -/

namespace ParserProofs.Runtime.DefinitelyNullReceiverResolverOutcome

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  chosenCallee : Bool
  ambiguousOverloadDiagnostic : Bool

structure Result where
  outcome : UInt64

-- @describe word ParserProofs.Runtime.DefinitelyNullReceiverResolverOutcome.run
def run (input : Input) : Result :=
  ⟨resolverOutcomeToUInt64 (resolverOutcome input.chosenCallee input.ambiguousOverloadDiagnostic)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverResolverOutcome

/- Typed scalar-ABI bridge for one extension-call argument applicability step. -/

namespace ParserProofs.Runtime.ExtensionCallArgumentApplicability

open ParserProofs.ExtensionCallApplicability

structure Input where
  stage : UInt8
  shape : UInt8
  mappingFound : Bool
  rawTypeFound : Bool
  lambdaParametersEmpty : Bool
  lambdaParameterCount : UInt64
  expectedIsFunctionType : Bool
  expectedFunctionParamCount : UInt64
  expectedSAMFunctionFound : Bool
  expectedSAMFunctionParamCount : UInt64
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

structure Result where
  action : UInt8

def decodeShape : UInt8 → ArgumentShape
  | 1 => .lambda
  | 2 => .callableRef
  | _ => .normal

def decodeStage : UInt8 → OracleStage
  | 1 => .expectedSAM
  | 2 => .subtype
  | 3 => .conversion
  | 4 => .integerLiteral
  | 5 => .parameterSAM
  | _ => .initial

def encodeAction : ArgumentAction → UInt8
  | .accept => 0
  | .reject => 1
  | .needExpectedSAM => 2
  | .needSubtype => 3
  | .needConversion => 4
  | .needIntegerLiteral => 5
  | .needParameterSAM => 6

-- @describe scalar ParserProofs.Runtime.ExtensionCallArgumentApplicability.run
def run (input : Input) : Result :=
  let facts : ArgumentFacts := {
    shape := decodeShape input.shape
    mappingFound := input.mappingFound
    rawTypeFound := input.rawTypeFound
    lambdaParametersEmpty := input.lambdaParametersEmpty
    lambdaParameterCount := input.lambdaParameterCount.toNat
    expectedIsFunctionType := input.expectedIsFunctionType
    expectedFunctionParamCount := input.expectedFunctionParamCount.toNat
    expectedSAMFunctionFound := input.expectedSAMFunctionFound
    expectedSAMFunctionParamCount := input.expectedSAMFunctionParamCount.toNat
    expectedIsAny := input.expectedIsAny
    expectedIsError := input.expectedIsError
    expectedContainsAnyTypeParam := input.expectedContainsAnyTypeParam
    hasActualType := input.hasActualType
    actualIsError := input.actualIsError
    actualIsAny := input.actualIsAny
    actualContainsAnyTypeParam := input.actualContainsAnyTypeParam
    parameterContainsAnyTypeParam := input.parameterContainsAnyTypeParam
    isSpread := input.isSpread
    subtypeMatch := input.subtypeMatch
    conversionAvailable := input.conversionAvailable
    integerLiteralFits := input.integerLiteralFits
    actualIsFunctionType := input.actualIsFunctionType
    parameterSAMFunctionFound := input.parameterSAMFunctionFound
  }
  ⟨encodeAction (argumentActionAtStage (decodeStage input.stage) facts)⟩

end ParserProofs.Runtime.ExtensionCallArgumentApplicability

/- Typed word-ABI bridge for extension-call explicit type argument shape. -/

namespace ParserProofs.Runtime.ExtensionCallTypeArguments

open ParserProofs.ExtensionCallApplicability

structure Input where
  hasExplicitTypeArgs : Bool
  isConstructor : Bool
  typeParameterCount : UInt64
  classTypeParameterCount : UInt64
  explicitTypeArgCount : UInt64

structure Result where
  accepted : Bool

-- @describe scalar ParserProofs.Runtime.ExtensionCallTypeArguments.run
def run (input : Input) : Result :=
  ⟨explicitTypeArgsMatch
    input.hasExplicitTypeArgs input.isConstructor
    input.typeParameterCount.toNat input.classTypeParameterCount.toNat input.explicitTypeArgCount.toNat⟩

end ParserProofs.Runtime.ExtensionCallTypeArguments

/-
Row-shaped extension shadow filter for the generated word binding.
Input is the flat row encoding: nine words per candidate — symbol identity
token, fully-qualified-name token, receiver token, parameter-list token,
return-type token, type-parameter arity, suspend flag, bundled-provenance
flag, and signature-presence flag. A word count that is not a multiple of
the row width is invalid and yields valid = 0.
-/

namespace ParserProofs.Runtime.ExtensionShadowFilterScan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  indices : Array UInt64

private def inputAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def rowAt (words : Array UInt64) (row : Nat) :
    ParserProofs.ExtensionShadowFilter.ShadowCandidate :=
  let base := row * 9
  { id := (inputAt words base).toNat
    fqName := (inputAt words (base + 1)).toNat
    receiver := (inputAt words (base + 2)).toNat
    params := (inputAt words (base + 3)).toNat
    returnType := (inputAt words (base + 4)).toNat
    typeParamArity := (inputAt words (base + 5)).toNat
    isSuspend := inputAt words (base + 6) != 0
    isBundled := inputAt words (base + 7) != 0
    signaturePresent := inputAt words (base + 8) != 0 }

private def decodeRows (words : Array UInt64) (count : Nat) :
    List ParserProofs.ExtensionShadowFilter.ShadowCandidate :=
  (List.range count).map fun row => rowAt words row

-- @describe word ParserProofs.Runtime.ExtensionShadowFilterScan.run
def run (input : Input) : Result :=
  if input.words.size % 9 != 0 then ⟨0, #[]⟩ else
  let count := input.words.size / 9
  let candidates := decodeRows input.words count
  let indices := ParserProofs.ExtensionShadowFilter.survivorIndices candidates
  ⟨1, (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.ExtensionShadowFilterScan

/-
Record-shaped implicit-member probe classification for the generated word
binding. Numeric tags are decoded into the proof module's typed shape before
the acquisition policy runs, so unknown tags degrade to the same no-probe
shape rather than selecting a type accidentally.
-/

namespace ParserProofs.Runtime.ImplicitMemberProbe

open ParserProofs.ImplicitMemberProbe

structure Input where
  expressionKind : UInt64
  binaryOperator : UInt64
  unaryOperator : UInt64
  unaryOperandKind : UInt64

structure Result where
  acquisitionMethod : UInt64

-- @describe word ParserProofs.Runtime.ImplicitMemberProbe.run
def run (input : Input) : Result :=
  let shape : ArgumentShape := {
    expressionKind := expressionKindFromUInt64 input.expressionKind
    binaryOperator := binaryOperatorFromUInt64 input.binaryOperator
    unaryOperator := unaryOperatorFromUInt64 input.unaryOperator
    unaryOperandKind := expressionKindFromUInt64 input.unaryOperandKind
  }
  { acquisitionMethod := acquisitionMethodToUInt64 (ParserProofs.ImplicitMemberProbe.acquisitionMethod shape) }

end ParserProofs.Runtime.ImplicitMemberProbe

set_option warningAsError true

namespace ParserProofs.Runtime.ImplicitPropertyReceiverFFI

open ParserProofs.ImplicitPropertyReceiver

private def candidateCode : Candidate → UInt8
  | .backingFieldOwner => 0
  | .extensionReceiver => 1
  | .nominalOwner => 2
  | .capturedOwner => 3
  | .capturedSubtype => 4
  | .objectLiteralCapture => 5
  | .inheritedCompanion => 6
  | .activeReceiver => 7

@[extern "kswiftk_lean_probe_implicit_property_receiver"]
opaque probe (context : USize) (candidate : UInt8) : IO Bool

-- @describe borrowedQueryScan ParserProofs.Runtime.ImplicitPropertyReceiverFFI.selectReceiver ParserProofs.Runtime.ImplicitPropertyReceiverFFI.probe
@[export kswiftk_lean_implicit_property_receiver_select]
def selectReceiver (context : USize) : IO UInt64 := do
  let selection ← select fun candidate => probe context (candidateCode candidate)
  return if selection.isSome then 1 else 0

end ParserProofs.Runtime.ImplicitPropertyReceiverFFI

namespace ParserProofs.Runtime.IndexedOperatorExtensionFFI

open ParserProofs.IndexedOperatorExtension

@[extern "kswiftk_lean_indexed_operator_extension_query"]
opaque query (context : USize) (index : USize) : UInt8

def tierIndex : Tier → USize
  | .local => 0 | .member => 1 | .scoped => 2 | .synthetic => 3 | .bundled => 4

def factIndex : CandidateFact → USize
  | .isOperatorFunction => 0 | .hasMemberOwner => 1 | .isSynthetic => 2
  | .isImported => 3 | .hasPropertyParent => 4 | .declaresReceiver => 5
  | .isHidden => 6 | .isAccessible => 7 | .isReplacedExpect => 8
  | .receiverMatches => 9 | .isDslBlocked => 10 | .isViable => 11

@[export kswiftk_lean_indexed_operator_extension_compute]
def compute (mode : UInt8) (argument context : USize) : UInt8 :=
  let lookup := fun index => query context index != 0
  let fact := fun key => lookup (factIndex key)
  let result := match mode with
    | 0 => (firstTier fun tier => lookup (tierIndex tier)).isSome
    | 1 => (firstMemberGroup (fun index => lookup (USize.ofNat index)) 0 argument.toNat).isSome
    | 2 => eligible .ordinary (argument != 0) fact
    | 3 => eligible .member false fact
    | 4 => eligible .synthetic (argument != 0) fact
    | _ => false
  if result then 1 else 0

end ParserProofs.Runtime.IndexedOperatorExtensionFFI

namespace ParserProofs.Runtime.LocalOperatorExtensionFFI

open ParserProofs.LocalOperatorExtension

@[extern "kswiftk_lean_local_operator_extension_query"]
opaque query (context candidate fact : USize) : UInt8

@[extern "kswiftk_lean_local_operator_extension_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

def factIndex : CandidateFact → USize
  | .hasLocalBinding => 0
  | .hasSymbol => 1
  | .isFunction => 2
  | .isLocalFunction => 3
  | .isOperatorFunction => 4
  | .hasSignature => 5
  | .hasDeclaredReceiver => 6
  | .declaresExtensionReceiver => 7
  | .isHidden => 8
  | .isAccessible => 9
  | .isReplacedExpect => 10
  | .receiverMatches => 11
  | .isViable => 12

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.LocalOperatorExtensionFFI.compute ParserProofs.Runtime.LocalOperatorExtensionFFI.query ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord
@[export kswiftk_lean_local_operator_extension_compute]
def compute (context candidateCount : USize) (receiverIsError hasCall : UInt8) : IO UInt64 := do
  let selected := select (receiverIsError != 0) candidateCount.toNat (hasCall != 0) fun candidate fact =>
    query context (USize.ofNat candidate) (factIndex fact) != 0
  let mut written := 0
  for candidate in selected do
    writeWord context candidate.toUInt64
    written := written + 1
  return written.toUInt64

end ParserProofs.Runtime.LocalOperatorExtensionFFI

namespace ParserProofs.Runtime.RangeSourceMemberResolution

open ParserProofs.RangeSourceMemberResolution

structure ResolutionInput where
  hasClassType : Bool
  nominalKind : UInt8
  isRangeExpr : Bool
  allowSyntacticRangeExpression : Bool
  isFloatingPointRangeExpr : Bool
  isCharRangeExpr : Bool
  isULongRangeExpr : Bool
  isUIntRangeExpr : Bool
  primitiveType : UInt8
  isDownTo : Bool

structure ResolutionResult where
  markerKind : UInt8
  receiverKind : UInt8
  lookupTypeKind : UInt8

private def encodeOptional : Option ReceiverKind → UInt8
  | some kind => encodeReceiverKind kind
  | none => 0

-- @describe word ParserProofs.Runtime.RangeSourceMemberResolution.run
def run (input : ResolutionInput) : ResolutionResult :=
  let marker := markerKind
    input.hasClassType
    (decodeReceiverKind input.nominalKind)
    input.isRangeExpr
    input.allowSyntacticRangeExpression
    input.isFloatingPointRangeExpr
    input.isCharRangeExpr
    input.isULongRangeExpr
    input.isUIntRangeExpr
    (decodePrimitiveType input.primitiveType)
  let receiver := memberCallReceiverKind marker input.isDownTo
  ⟨encodeOptional marker, encodeOptional receiver, encodeOptional (lookupTypeKind receiver)⟩

end ParserProofs.Runtime.RangeSourceMemberResolution

set_option warningAsError true

namespace ParserProofs.Runtime.SourceBackedFlatMapOverloadFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def failure : UInt64 := 18446744073709551615

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def decodeCandidates : Nat → List UInt64 → List FlatMapCandidate
  | 0, _ => []
  | Nat.succ remaining,
      isFunction :: isSourceBacked :: hasSignature :: parameterCount :: hasReceiver ::
        receiverIsIterable :: hasTransformFunction :: transformReturnsSequence :: rest =>
      { isFunction := isFunction != 0
        isSourceBacked := isSourceBacked != 0
        hasSignature := hasSignature != 0
        parameterCount := parameterCount.toNat
        hasReceiver := hasReceiver != 0
        receiverIsIterable := receiverIsIterable != 0
        hasTransformFunction := hasTransformFunction != 0
        transformReturnsSequence := transformReturnsSequence != 0 } ::
        decodeCandidates remaining rest
  | Nat.succ _, _ => []

def selectEncoded (values : List UInt64) : Option UInt64 := do
  -- Keep the original Iterable discriminator and three-word header.
  -- The Sequence selector has no callers after ordinary resolution.
  guard (inputAt values 0 == 1)
  let lambdaReturnsSequenceWord := inputAt values 1
  let candidateCount := (inputAt values 2).toNat
  guard (lambdaReturnsSequenceWord ≤ 1 && values.length == 3 + candidateCount * 8)
  let candidates := decodeCandidates candidateCount (values.drop 3)
  guard (candidates.length == candidateCount)
  let selected := selectSourceBackedFlatMapOverload (lambdaReturnsSequenceWord != 0) candidates
  return selected.map UInt64.ofNat |>.getD failure

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 3 then return failure
  let values ← readValues context inputCount.toNat
  let some selected := selectEncoded values | return failure
  writeOutput context 0 selected
  return 1

@[export kswiftk_lean_source_backed_flat_map_overload_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SourceBackedFlatMapOverloadFFI

namespace ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  selected : UInt64

-- @describe word ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped.run
def run (input : Input) : Result :=
  match SourceBackedFlatMapOverloadFFI.selectEncoded input.words.toList with
  | none => ⟨false, SourceBackedFlatMapOverloadFFI.failure⟩
  | some selected => ⟨true, selected⟩

end ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped
