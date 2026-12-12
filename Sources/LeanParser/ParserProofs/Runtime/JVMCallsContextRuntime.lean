import ParserProofs.JVMCallsContext

set_option warningAsError true

/-
Byte-array JVM argument-mapping planning for the generated word binding.
-/

namespace ParserProofs.Runtime.JVMArgumentMappingPlan

def rowWidth : Nat := 27

structure ScanInput where
  bytes : ByteArray
  contextParameterCount : UInt64
  valueParameterCount : UInt64
  hasVararg : UInt64
  varargIndexPlusOne : UInt64
  argumentCount : UInt64

structure ScanResult where
  words : Array UInt64

def byteAt (bytes : ByteArray) (index : Nat) : Nat :=
  (bytes.data.getD index 0).toNat

def wordAt (bytes : ByteArray) (index : Nat) : Nat := Id.run do
  let mut result := 0
  for byteIndex in [0:8] do
    result := result + byteAt bytes (index + byteIndex) * 2 ^ (byteIndex * 8)
  return result

def decodeArgument (bytes : ByteArray) (row : Nat) : ParserProofs.JVMArgumentMappingPlan.ArgumentInput :=
  let offset := row * rowWidth
  { hasContextMapping := byteAt bytes offset != 0
    contextIndex := wordAt bytes (offset + 1)
    hasParameterMapping := byteAt bytes (offset + 9) != 0
    parameterIndex := wordAt bytes (offset + 10)
    hasLabelParameter := byteAt bytes (offset + 18) != 0
    labelParameterIndex := wordAt bytes (offset + 19) }

def decodeArguments (bytes : ByteArray) (count : Nat) : List ParserProofs.JVMArgumentMappingPlan.ArgumentInput := Id.run do
  let mut reversed := []
  for row in [0:count] do
    reversed := decodeArgument bytes row :: reversed
  return reversed.reverse

def validFlags (bytes : ByteArray) (count : Nat) : Bool := Id.run do
  for row in [0:count] do
    let offset := row * rowWidth
    if byteAt bytes offset > 1 || byteAt bytes (offset + 9) > 1 || byteAt bytes (offset + 18) > 1 then
      return false
  return true

def encodeDecision (decision : ParserProofs.JVMArgumentMappingPlan.Decision) : List UInt64 :=
  [UInt64.ofNat decision.action, UInt64.ofNat decision.index]

-- @describe word ParserProofs.Runtime.JVMArgumentMappingPlan.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let count := input.argumentCount.toNat
  let invalidVarargShape :=
    input.hasVararg > 1
      || (input.hasVararg == 1 && input.varargIndexPlusOne == 0)
      || (input.hasVararg == 0 && input.varargIndexPlusOne != 0)
  if bytes.size != count * rowWidth || !validFlags bytes count || invalidVarargShape then
    ⟨#[]⟩
  else
    let configuration : ParserProofs.JVMArgumentMappingPlan.Configuration := {
      contextParameterCount := input.contextParameterCount.toNat
      valueParameterCount := input.valueParameterCount.toNat
      hasVararg := input.hasVararg == 1
      varargIndex := if input.varargIndexPlusOne == 0 then 0 else input.varargIndexPlusOne.toNat - 1
    }
    let plan := ParserProofs.JVMArgumentMappingPlan.plan configuration (decodeArguments bytes count)
    let words := UInt64.ofNat plan.length :: plan.flatMap encodeDecision
    ⟨words.toArray⟩

end ParserProofs.Runtime.JVMArgumentMappingPlan

namespace ParserProofs.Runtime.JVMContextResolutionFFI

open ParserProofs.JVMContextResolution

@[extern "kswiftk_lean_jvm_context_probe"]
opaque probe (context : USize) (kind : UInt8) (index : USize) : IO UInt8

@[export kswiftk_lean_jvm_context_resolution_compute]
def compute (context : USize) (hasBoundSymbol : UInt8) (scopeCount implicitCount : USize) : IO UInt64 := do
  let compatible (query : Query) : IO Bool := do
    let result ← match query with
      | .boundReceiver => probe context 0 0
      | .local scope => probe context 1 (USize.ofNat scope)
      | .implicit index => probe context 2 (USize.ofNat index)
    return result != 0
  return if ← resolve compatible (hasBoundSymbol != 0) scopeCount.toNat implicitCount.toNat then 1 else 0

end ParserProofs.Runtime.JVMContextResolutionFFI

namespace ParserProofs.Runtime.JVMDefaultCallableShape

structure Input where
  parameterCount : UInt64
  defaultParameterCount : UInt64
  hasDispatch : UInt8
  hasExtension : UInt8
  isSuspend : UInt8

structure Result where
  parameterStartPlusOne : UInt64

-- @describe word ParserProofs.Runtime.JVMDefaultCallableShape.run
def run (input : Input) : Result :=
  let start := ParserProofs.JVMDefaultCallableShape.parameterStart
    input.parameterCount.toNat input.defaultParameterCount.toNat
    (input.hasDispatch != 0) (input.hasExtension != 0) (input.isSuspend != 0)
  ⟨start.elim 0 (fun index => UInt64.ofNat (index + 1))⟩

end ParserProofs.Runtime.JVMDefaultCallableShape

namespace ParserProofs.Runtime.JVMImplicitReceiverFFI

open ParserProofs.JVMImplicitReceiver

private def sourceByte : Source → UInt32
  | .contextual => 1
  | .outer => 2
  | .extensionValue => 3
  | .thisValue => 4

@[export kswiftk_lean_jvm_implicit_receiver_compute]
def compute (memberExtension : Bool) : UInt32 :=
  (candidates memberExtension).foldr (fun source remaining => sourceByte source ||| (remaining <<< 8)) 0

end ParserProofs.Runtime.JVMImplicitReceiverFFI

namespace ParserProofs.Runtime.JVMImportedContextArgumentsFFI

open ParserProofs.JVMImportedContextArguments

@[export kswiftk_lean_jvm_imported_context_arguments_compute]
def compute (contextCount sourceCount signatureContextCount signatureParameterCount : UInt64)
    (hasReceiver hasContextMapping : Bool) : UInt8 :=
  let signature : Signature :=
    ⟨signatureContextCount.toNat, signatureParameterCount.toNat, hasContextMapping⟩
  match classify contextCount.toNat sourceCount.toNat hasReceiver signature with
  | .invalid => 0
  | .explicit => 1
  | .implicit => 2

end ParserProofs.Runtime.JVMImportedContextArgumentsFFI

namespace ParserProofs.Runtime.JVMInlineArgumentPlan

structure Input where
  values : Array UInt64

structure Result where
  words : Array UInt64

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (values.getD index 0).toNat

private def bit (value bitIndex : Nat) : Bool :=
  (value / (2 ^ bitIndex)) % 2 == 1

private def parameterAt (values : Array UInt64) (index : Nat) : ParserProofs.JVMInlineArgumentPlan.ParameterFacts :=
  let flags := natAt values (2 + index)
  {
    isNoinline := bit flags 0
    isCrossinline := bit flags 1
    typeIsTypeParam := bit flags 2
    hasDefault := bit flags 3
    defaultIsLambdaLiteral := bit flags 4
  }

private def expressionKind (value : Nat) : ParserProofs.JVMInlineArgumentPlan.ExpressionKind :=
  match value with
  | 1 => .lambdaLiteral
  | 2 => .nameRef
  | _ => .other

private def argumentAt (values : Array UInt64) (parameterCount index : Nat) : ParserProofs.JVMInlineArgumentPlan.ArgumentFacts :=
  let base := 2 + parameterCount + index * 5
  {
    mappedParameter := if natAt values base == 0 then none else some (natAt values (base + 1))
    expressionKind := expressionKind (natAt values (base + 2))
    isShadowed := natAt values (base + 3) != 0
    hasForwardBinding := natAt values (base + 4) != 0
  }

private def explicitActionCode : ParserProofs.JVMInlineArgumentPlan.ExplicitAction → UInt64
  | .inlineLiteral => 1
  | .forwardedInlineLambda => 2
  | .ordinaryValue => 3

private def defaultActionCode : ParserProofs.JVMInlineArgumentPlan.DefaultAction → UInt64
  | .inlineLiteral => 1
  | .ordinaryValue => 2

private def errorCode : ParserProofs.JVMInlineArgumentPlan.PlanError → UInt64
  | .invalidArgumentMapping => 1
  | .duplicateArgumentMapping => 2
  | .missingDefaultExpression => 3

private def encodeResult (result : ParserProofs.JVMInlineArgumentPlan.PlanResult) : Array UInt64 :=
  match result with
  | .invalid error => #[0, errorCode error, 0, 0]
  | .valid plan => Id.run do
    let mut words := #[1, 0, UInt64.ofNat plan.explicit.length, UInt64.ofNat plan.defaults.length]
    for step in plan.explicit do
      words := words.push (explicitActionCode step.action)
      words := words.push (UInt64.ofNat step.sourceIndex)
      words := words.push (UInt64.ofNat step.parameterIndex)
    for step in plan.defaults do
      words := words.push (defaultActionCode step.action)
      words := words.push (UInt64.ofNat step.parameterIndex)
    return words

-- @describe word ParserProofs.Runtime.JVMInlineArgumentPlan.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then
    ⟨#[0, 0, 0, 0]⟩
  else
    let parameterCount := natAt values 0
    let argumentCount := natAt values 1
    if values.size != 2 + parameterCount + argumentCount * 5 then
      ⟨#[0, 0, 0, 0]⟩
    else
      let parameters := (List.range parameterCount).map (parameterAt values)
      let arguments := (List.range argumentCount).map (argumentAt values parameterCount)
      ⟨encodeResult (ParserProofs.JVMInlineArgumentPlan.planInlineArguments parameters arguments)⟩

end ParserProofs.Runtime.JVMInlineArgumentPlan

/-
Flat row contract for local nominal capture storage planning.
Input rows have ten words: hasInfo, kind, hasCapturedType, hasPropertyType,
elementIsUnit, mutable, delegated, contractInitialized, isFunctionType, lateinit.
Output rows have ten words: included, captureIndex, storage, boxesUnit, mutable,
deferred, attachFunctionType, attachDelegateSymbol, attachLateName, useCapturedType.
-/

namespace ParserProofs.Runtime.JVMNominalCaptureStorage

open ParserProofs.JVMNominalCaptureStorage

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  rows : Array UInt64

private def inputWidth : Nat := 10
private def outputWidth : Nat := 10

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index == 1

private def isBoolWord (word : UInt64) : Bool :=
  word == 0 || word == 1

private def boolWord : Bool → UInt64
  | true => 1
  | false => 0

private def decodeKind (word : UInt64) : CaptureKind :=
  match word with
  | 0 => .local
  | 1 => .valueParameter
  | _ => .other

private def decodeRow (words : Array UInt64) (base : Nat) : CaptureFacts := {
  hasSymbolInfo := boolAt words (base + 0)
  kind := decodeKind (wordAt words (base + 1))
  hasCapturedLocalType := boolAt words (base + 2)
  hasPropertyType := boolAt words (base + 3)
  elementIsUnit := boolAt words (base + 4)
  mutable := boolAt words (base + 5)
  delegated := boolAt words (base + 6)
  contractInitialized := boolAt words (base + 7)
  semanticIsFunctionType := boolAt words (base + 8)
  lateinit := boolAt words (base + 9)
}

private def rowEncodingValid (words : Array UInt64) (base : Nat) : Bool :=
  isBoolWord (wordAt words (base + 0)) &&
  (wordAt words (base + 1)).toNat <= 2 &&
  isBoolWord (wordAt words (base + 2)) &&
  isBoolWord (wordAt words (base + 3)) &&
  isBoolWord (wordAt words (base + 4)) &&
  isBoolWord (wordAt words (base + 5)) &&
  isBoolWord (wordAt words (base + 6)) &&
  isBoolWord (wordAt words (base + 7)) &&
  isBoolWord (wordAt words (base + 8)) &&
  isBoolWord (wordAt words (base + 9))

private def storageCode : CaptureStorage → UInt64
  | .direct => 0
  | .delegatedObjectArray => 1
  | .elementArrayCell => 2

private def encodePlan (plan : CapturePlan) : Array UInt64 :=
  #[
    boolWord plan.included,
    UInt64.ofNat plan.captureIndex,
    storageCode plan.storage,
    boolWord plan.boxesUnit,
    boolWord plan.mutable,
    boolWord plan.deferredInitialization,
    boolWord plan.attachesFunctionType,
    boolWord plan.attachesDelegateSymbol,
    boolWord plan.attachesLateName,
    boolWord plan.usesCapturedLocalType
  ]

private def encodePlans (plans : List CapturePlan) : Array UInt64 := Id.run do
  let mut output := #[]
  for plan in plans do
    for word in encodePlan plan do
      output := output.push word
  return output

-- @describe word ParserProofs.Runtime.JVMNominalCaptureStorage.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let rowCount := words.size / inputWidth
  let shapeValid := words.size % inputWidth == 0
  let rowsValid := (List.range rowCount).all fun row =>
    rowEncodingValid words (row * inputWidth)
  let valid := shapeValid && rowsValid
  let candidates := (List.range rowCount).map fun row =>
    decodeRow words (row * inputWidth)
  let rows := if valid then encodePlans (layout candidates) else #[]
  ⟨if valid then 1 else 0, rows⟩

end ParserProofs.Runtime.JVMNominalCaptureStorage

namespace ParserProofs.Runtime.JVMStaticMembers

open ParserProofs.JVMStaticMembers

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: b4 :: b5 :: b6 :: b7 :: rest =>
    some (b0.toNat + (b1.toNat <<< 8) + (b2.toNat <<< 16) + (b3.toNat <<< 24) +
      (b4.toNat <<< 32) + (b5.toNat <<< 40) + (b6.toNat <<< 48) + (b7.toNat <<< 56), rest)
  | _ => none

def readBool (bytes : List UInt8) : Option (Bool × List UInt8) :=
  match readU64 bytes with
  | some (0, next) => some (false, next)
  | some (1, next) => some (true, next)
  | _ => none

def readString (bytes : List UInt8) : Option (String × List UInt8) :=
  match readU64 bytes with
  | none => none
  | some (count, afterLength) =>
    let payload := afterLength.take count
    if payload.length == count then
      match stringOfBytes payload with
      | some text => some (text, afterLength.drop count)
      | none => none
    else none

def readStrings (bytes : List UInt8) : Nat → Option (List String × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 =>
    match readString bytes with
    | none => none
    | some (text, next) =>
      match readStrings next count with
      | none => none
      | some (texts, finish) => some (text :: texts, finish)

def readCandidate (bytes : List UInt8) : Option (Candidate × List UInt8) := do
  let (hasSymbol, afterSymbol) ← readBool bytes
  let (modifiers, afterModifiers) ← readU64 afterSymbol
  let (isSuspend, afterSuspend) ← readBool afterModifiers
  let (resultIsUnit, afterUnit) ← readBool afterSuspend
  let (annotationCount, afterCount) ← readU64 afterUnit
  let (annotations, finish) ← readStrings afterCount annotationCount
  return (⟨hasSymbol, modifiers &&& modifierPrivateBit != 0,
    modifiers &&& modifierProtectedBit != 0, isSuspend, resultIsUnit, annotations⟩, finish)

def readCandidates (bytes : List UInt8) : Nat → Option (List Candidate × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 =>
    match readCandidate bytes with
    | none => none
    | some (candidate, next) =>
      match readCandidates next count with
      | none => none
      | some (candidates, finish) => some (candidate :: candidates, finish)

def parseInput (bytes : List UInt8) : Option (Bool × List Candidate) := do
  let (candidateCount, afterCount) ← readU64 bytes
  let (ownerIsInterface, afterOwner) ← readBool afterCount
  let (candidates, finish) ← readCandidates afterOwner candidateCount
  if finish.isEmpty then return (ownerIsInterface, candidates) else failure

def boolWord : Bool → UInt64
  | false => 0
  | true => 1

def appendPolicy (output : Array UInt64) (policy : Policy) : Array UInt64 :=
  output.push (boolWord policy.generate)
    |>.push (UInt64.ofNat policy.access)
    |>.push (boolWord policy.isSuspend)
    |>.push (boolWord policy.resultIsUnit)
    |>.push (boolWord policy.isJvmSynthetic)
    |>.push (boolWord policy.isSynthetic)
    |>.push (boolWord policy.isMetadataHidden)
    |>.push (boolWord policy.checksParameters)

def encodePolicies (policies : List Policy) : Array UInt64 :=
  policies.foldl appendPolicy #[UInt64.ofNat policies.length]

-- @describe word ParserProofs.Runtime.JVMStaticMembers.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[]⟩
  | some (ownerIsInterface, candidates) =>
    ⟨encodePolicies (policiesFor ownerIsInterface candidates)⟩

end ParserProofs.Runtime.JVMStaticMembers
