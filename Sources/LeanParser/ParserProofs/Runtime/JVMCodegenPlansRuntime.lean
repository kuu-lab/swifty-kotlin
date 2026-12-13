import ParserProofs.JVMCodegenPlans
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

/-
Record-shaped JVM branch patch operand selection for the generated scalar binding.
-/

namespace ParserProofs.Runtime.JVMBranchPatch

open ParserProofs.JVMBranchPatch

structure Input where
  codeSize : UInt64
  opcodePC : UInt64
  targetPC : UInt64
  wide : UInt8

structure Result where
  operand : UInt64

-- @describe word ParserProofs.Runtime.JVMBranchPatch.run
def run (input : Input) : Result :=
  let width : Width := if input.wide != 0 then .wide else .short
  let target := if input.targetPC == 18446744073709551615 then none else some input.targetPC.toNat
  match plan width input.codeSize.toNat input.opcodePC.toNat target with
  | some operand => ⟨UInt64.ofNat operand⟩
  | none => ⟨4294967296⟩

end ParserProofs.Runtime.JVMBranchPatch

namespace ParserProofs.Runtime.JVMInverseBranch

structure Input where
  opcode : UInt8

structure Result where
  inverse : UInt8

def inverseOpcode (op : UInt8) : UInt8 :=
  if 0x99 ≤ op ∧ op ≤ 0xA6 then
    if op &&& 1 = 1 then op + 1 else op - 1
  else 0

-- @describe scalar ParserProofs.Runtime.JVMInverseBranch.run
def run (input : Input) : Result := ⟨inverseOpcode input.opcode⟩

end ParserProofs.Runtime.JVMInverseBranch

/-
Typed JVM collection aggregate planning exposed through the generated scalar binding.
-/

namespace ParserProofs.Runtime.JVMCollectionAggregatePlan

open ParserProofs.JVMAggregateNumeric
open ParserProofs.JVMCollectionAggregatePlan

structure Input where
  operation : UInt8
  typeOwner : UInt8
  expressionOwner : UInt8
  argumentCount : UInt8
  firstArgumentIsSpread : UInt8
  isExtension : UInt8
  projection : UInt8
  elementType : UInt8
  elementNullability : UInt8
  primitiveNullability : UInt8
  callbackShape : UInt8

structure Result where
  selection : UInt8
  elementType : UInt8
  accumulatorType : UInt8
  usesCounter : UInt8
  emptyAverageIsNaN : UInt8
  rejection : UInt8
  callbackRejected : UInt8

def decodeOperation : UInt8 → Operation
  | 1 => .sum
  | 2 => .average
  | 3 => .runningReduce
  | _ => .unknown

def decodeOwner : UInt8 → Owner
  | 1 => .iterable
  | 2 => .collection
  | 3 => .list
  | 4 => .set
  | 5 => .arrayList
  | 6 => .intRange
  | 7 => .intProgression
  | 8 => .other
  | _ => .unavailable

def decodeProjection : UInt8 → Projection
  | 1 => .invariant
  | 2 => .out
  | 3 => .input
  | 4 => .star
  | _ => .unavailable

def decodeElement : UInt8 → Option Element
  | 1 => some .byte
  | 2 => some .short
  | 3 => some .int
  | 4 => some .long
  | 5 => some .float
  | 6 => some .double
  | 7 => some .ubyte
  | 8 => some .ushort
  | 9 => some .uint
  | 10 => some .ulong
  | 11 => some .char
  | 12 => some .boolean
  | _ => none

def decodeNullability : UInt8 → Nullability
  | 1 => .nonNull
  | 2 => .nullable
  | 3 => .platform
  | _ => .unknown

def decodeCallbackShape : UInt8 → CallbackShape
  | 1 => .binary
  | 2 => .otherArity
  | 3 => .notFunction
  | _ => .unavailable

def encodeSelection : Selection → UInt8
  | .none => 0
  | .runningReduce => 1
  | .numericAggregate => 2

def encodeElement : Option Element → UInt8
  | some .byte => 1
  | some .short => 2
  | some .int => 3
  | some .long => 4
  | some .float => 5
  | some .double => 6
  | some .ubyte => 7
  | some .ushort => 8
  | some .uint => 9
  | some .ulong => 10
  | some .char => 11
  | some .boolean => 12
  | none => 0

def encodeNumericType : Option NumericType → UInt8
  | some .int => 1
  | some .long => 2
  | some .float => 3
  | some .double => 4
  | some .uint => 5
  | some .ulong => 6
  | none => 0

def encodeRejection : Rejection → UInt8
  | .none => 0
  | .unsupportedOperation => 1
  | .invalidArgumentCount => 2
  | .spreadArgument => 3
  | .unsupportedOwner => 4
  | .extensionCall => 5
  | .missingElementType => 6
  | .rejectedProjection => 7
  | .nullableElement => 8
  | .nonPrimitiveElement => 9
  | .unsupportedElementType => 10

def encodeBool (value : Bool) : UInt8 :=
  if value then 1 else 0

-- @describe scalar ParserProofs.Runtime.JVMCollectionAggregatePlan.run
def run (input : Input) : Result :=
  let typed : ParserProofs.JVMCollectionAggregatePlan.Input := {
    operation := decodeOperation input.operation
    typeOwner := decodeOwner input.typeOwner
    expressionOwner := decodeOwner input.expressionOwner
    argumentCount := input.argumentCount.toNat
    firstArgumentIsSpread := input.firstArgumentIsSpread != 0
    isExtension := input.isExtension != 0
    projection := decodeProjection input.projection
    elementType := decodeElement input.elementType
    elementNullability := decodeNullability input.elementNullability
    primitiveNullability := decodeNullability input.primitiveNullability
    callbackShape := decodeCallbackShape input.callbackShape
  }
  let result := ParserProofs.JVMCollectionAggregatePlan.plan typed
  {
    selection := encodeSelection result.selection
    elementType := encodeElement result.elementType
    accumulatorType := encodeNumericType result.accumulatorType
    usesCounter := encodeBool result.usesCounter
    emptyAverageIsNaN := encodeBool result.emptyAverageIsNaN
    rejection := encodeRejection result.rejection
    callbackRejected := encodeBool result.callbackRejected
  }

end ParserProofs.Runtime.JVMCollectionAggregatePlan

namespace ParserProofs.Runtime.JVMDataObjectSynthesis

open ParserProofs.JVMDataObjectSynthesis

structure Input where
  values : Array UInt64

structure Result where
  valid : Bool
  mask : UInt64

private def readList (values : Array UInt64) (offset : Nat) : Option (List Nat × Nat) := do
  let size ← values[offset]?
  let start := offset + 1
  let stop := start + size.toNat
  if stop > values.size then none
  else some ((values.extract start stop).toList.map UInt64.toNat, stop)

-- Node count followed by one row per nominal, starting with the data object.
-- Each row is a length-prefixed list of (signature index * 2 + final bit)
-- followed by a length-prefixed list of parent indices. The data object's
-- existing declarations carry the final bit because they always block synthesis.
private def decode (values : Array UInt64) : Option (Array Nominal) := do
  let count := (← values[0]?).toNat
  if count == 0 || count > (values.size - 1) / 2 then failure
  let mut offset := 1
  let mut nominals := #[]
  for _ in [0:count] do
    let (methods, next) ← readList values offset
    let (parents, endPos) ← readList values next
    if methods.any (· ≥ 6) || parents.any (· ≥ count) then failure
    nominals := nominals.push ⟨methods.map (fun word => (word / 2, word % 2 == 1)), parents⟩
    offset := endPos
  if offset != values.size then none else some nominals

-- @describe word ParserProofs.Runtime.JVMDataObjectSynthesis.run
def run (input : Input) : Result :=
  match decode input.values with
  | none => ⟨false, 0⟩
  | some nominals =>
    let mask := [0, 1, 2].foldl (fun mask method =>
      if shouldSynthesize method nominals then mask + 2 ^ method else mask) 0
    ⟨true, mask.toUInt64⟩

end ParserProofs.Runtime.JVMDataObjectSynthesis

namespace ParserProofs.Runtime.JVMEnumEntryInitialization

private def absent : UInt64 := 0xffffffffffffffff

private def optionalID (wire : UInt64) : Option UInt64 :=
  if wire == absent then none else some wire

@[export kswiftk_lean_jvm_enum_entry_plan]
def entryPlan (owner name bodyOwner bodyName bound primary : UInt64) (declared : Array UInt64) : UInt64 :=
  match ParserProofs.JVMEnumEntryInitialization.plan owner name (optionalID bodyOwner)
      (optionalID bodyName) (optionalID bound) (optionalID primary) declared with
  | none => absent
  | some result => (result.constructor <<< 1) ||| (if result.usesEntryClass then 1 else 0)

@[export kswiftk_lean_jvm_enum_entry_needs_default_arguments]
def needsDefaultArguments (masks : Array UInt32) : Bool :=
  ParserProofs.JVMEnumEntryInitialization.needsDefaultArguments masks

end ParserProofs.Runtime.JVMEnumEntryInitialization

namespace ParserProofs.Runtime.JVMFinalizerPlanFFI

open ParserProofs.JVMFinalizerPlan
open ParserProofs.Runtime.LeanBatch

private def decodeDepth (word : UInt64) : Option Nat :=
  if word == (18446744073709551615 : UInt64) then none else some word.toNat

@[export kswiftk_lean_jvm_exited_finalizer_indices]
def exitedFinalizerIndicesBatch (context inputCount : USize) : IO Unit := do
  let leavingLoop := decodeDepth (← read context 0)
  let leavingInline := decodeDepth (← read context 1)
  let mut loopDepths := #[]
  for index in [2:inputCount.toNat] do
    loopDepths := loopDepths.push (← read context (USize.ofNat index)).toNat
  for index in exitedFinalizerIndices loopDepths leavingLoop leavingInline do
    append context (UInt64.ofNat index)

@[export kswiftk_lean_jvm_live_finalizer_regions]
def liveFinalizerRegionsBatch (context inputCount : USize) : IO Unit := do
  let regionDepth := (← read context 0).toNat
  let mut activeStarts := #[]
  for index in [1:inputCount.toNat] do
    activeStarts := activeStarts.push ((← read context (USize.ofNat index)) != 0)
  for index in liveFinalizerRegions regionDepth activeStarts do
    append context (UInt64.ofNat index)

end ParserProofs.Runtime.JVMFinalizerPlanFFI

namespace ParserProofs.Runtime.JVMRangeStepPlan

open ParserProofs.JVMRangeStepPlan

structure Input where
  receiverType : UInt8
  isCharRangeExpr : UInt8
  isUnsignedRangeExpr : UInt8
  isRangeExpr : UInt8
  resolvedLong : UInt8
  literalType : UInt8
  valueType : UInt8
  valueBits : UInt64

structure Result where
  planCode : UInt8

def decodeReceiverType : UInt8 → ReceiverType
  | 1 => .intRange
  | 2 => .intProgression
  | 3 => .longRange
  | 4 => .longProgression
  | 5 => .charRange
  | 6 => .charProgression
  | _ => .other

def decodeLiteralType : UInt8 → LiteralType
  | 1 => .int
  | 2 => .long
  | _ => .other

def decodeValueType : UInt8 → ValueType
  | 1 => .int
  | 2 => .long
  | _ => .other

def progressionCode : Progression → UInt8
  | .int => 1
  | .long => 2
  | .char => 3

def argumentActionCode : ArgumentAction → UInt8
  | .convert => 0
  | .intLiteralAsInt => 1
  | .intLiteralAsLong => 2
  | .longLiteralAsLong => 3
  | .intLiteralOutOfRange => 4
  | .longLiteralRequiresLong => 5
  | .valueRequiresInt => 6
  | .valueRequiresLong => 7

def encodePlan (plan : Plan) : UInt8 :=
  progressionCode plan.progression ||| (argumentActionCode plan.argumentAction <<< 2)

-- @describe scalar ParserProofs.Runtime.JVMRangeStepPlan.run
def run (input : Input) : Result :=
  let receiver : Receiver := ⟨
    decodeReceiverType input.receiverType,
    input.isCharRangeExpr != 0,
    input.isUnsignedRangeExpr != 0,
    input.isRangeExpr != 0,
    input.resolvedLong != 0
  ⟩
  match plan receiver (decodeLiteralType input.literalType) (decodeValueType input.valueType) input.valueBits with
  | some result => ⟨encodePlan result⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.JVMRangeStepPlan

/-
Pure JVM Sequence aggregate planning exposed through the generated word binding.
-/

namespace ParserProofs.Runtime.JVMSequenceAggregatePlan

structure Input where
  operation : UInt64
  projection : UInt64
  elementType : UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.JVMSequenceAggregatePlan.run
def run (input : Input) : Result :=
  if input.operation > 255 || input.projection > 255 || input.elementType > 255 then
    ⟨#[0, 0, 0, 0, 0]⟩
  else match ParserProofs.JVMSequenceAggregatePlan.plan
    input.operation.toUInt8 input.projection.toUInt8 input.elementType.toUInt8 with
    | none => ⟨#[0, 0, 0, 0, 0]⟩
    | some plan => ⟨#[
        1,
        plan.resultType.toUInt64,
        plan.accumulatorType.toUInt64,
        if plan.usesCounter then 1 else 0,
        if plan.emptyAverageIsNaN then 1 else 0,
      ]⟩

end ParserProofs.Runtime.JVMSequenceAggregatePlan

/-
Typed word-scan adapter for JVM sequence-builder name resolution. The wire
format is a count followed by fixed nine-word candidate rows; malformed rows
return status 2 instead of a valid negative answer.
-/

namespace ParserProofs.Runtime.JVMSequenceBuilderResolution

structure Input where
  words : Array UInt64
  requiresResolvedLibraryCalls : Bool
  hasName : Bool
  localShadowed : Bool
  kotlin : UInt64
  sequences : UInt64
  sequenceName : UInt64
  iteratorName : UInt64

structure Result where
  status : UInt64
  name : UInt64

private def rowWidth : Nat := 9

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index != 0

private def candidateAt (words : Array UInt64) (row : Nat) : ParserProofs.JVMSequenceBuilderResolution.Candidate :=
  let base := 1 + row * rowWidth
  { hasSymbol := boolAt words base
    isFunction := boolAt words (base + 1)
    isResidualStdlib := boolAt words (base + 2)
    isSynthetic := boolAt words (base + 3)
    name := (wordAt words (base + 4)).toNat
    fqNameCount := (wordAt words (base + 5)).toNat
    fqName0 := (wordAt words (base + 6)).toNat
    fqName1 := (wordAt words (base + 7)).toNat
    fqName2 := (wordAt words (base + 8)).toNat }

private def candidates (words : Array UInt64) (count : Nat) : List ParserProofs.JVMSequenceBuilderResolution.Candidate :=
  (List.range count).map (candidateAt words)

-- @describe word ParserProofs.Runtime.JVMSequenceBuilderResolution.run
def run (input : Input) : Result :=
  let count := (wordAt input.words 0).toNat
  if input.words.size != 1 + count * rowWidth then
    ⟨2, 0⟩
  else
    let env : ParserProofs.JVMSequenceBuilderResolution.Environment :=
      { requiresResolvedLibraryCalls := input.requiresResolvedLibraryCalls
        hasName := input.hasName
        localShadowed := input.localShadowed
        kotlin := input.kotlin.toNat
        sequences := input.sequences.toNat
        sequenceName := input.sequenceName.toNat
        iteratorName := input.iteratorName.toNat }
    match ParserProofs.JVMSequenceBuilderResolution.resolve env (candidates input.words count) with
    | some name => ⟨1, UInt64.ofNat name⟩
    | none => ⟨0, 0⟩

end ParserProofs.Runtime.JVMSequenceBuilderResolution

namespace ParserProofs.Runtime.JVMStringFormat

structure ScanInput where
  spreadFlags : Array UInt64
  symbolName : UInt64
  formatName : UInt64
  parentSegmentCount : UInt64
  parentFirst : UInt64
  parentSecond : UInt64
  parentThird : UInt64
  kotlinName : UInt64
  stringName : UInt64
  companionName : UInt64
  argumentCount : UInt64
  hasReceiver : UInt64

structure ScanResult where
  words : Array UInt64

private def binaryWord (word : UInt64) : Bool :=
  word == 0 || word == 1

-- @describe word ParserProofs.Runtime.JVMStringFormat.run
def run (input : ScanInput) : ScanResult :=
  let flagWords := input.spreadFlags.toList
  let validTransport :=
    flagWords.all binaryWord &&
      binaryWord input.hasReceiver &&
      flagWords.length == input.argumentCount.toNat - 1
  if !validTransport then
    ⟨#[UInt64.ofNat ParserProofs.JVMStringFormat.statusMalformed]⟩
  else
    let shape : ParserProofs.JVMStringFormat.CallShape := {
      symbolName := input.symbolName.toNat
      formatName := input.formatName.toNat
      parentSegmentCount := input.parentSegmentCount.toNat
      parentFirst := input.parentFirst.toNat
      parentSecond := input.parentSecond.toNat
      parentThird := input.parentThird.toNat
      kotlinName := input.kotlinName.toNat
      stringName := input.stringName.toNat
      companionName := input.companionName.toNat
      argumentCount := input.argumentCount.toNat
    }
    let flags := flagWords.map fun word => word == 1
    let applicable := ParserProofs.JVMStringFormat.applies shape
    let steps := ParserProofs.JVMStringFormat.evaluationSteps (input.hasReceiver == 1) flags
    let encoded := ParserProofs.JVMStringFormat.encodeDecision applicable steps
    ⟨(encoded.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.JVMStringFormat

namespace ParserProofs.Runtime.JVMValueCoroutineReturnPlan

structure Input where
  isAbstract : UInt8
  hasInitialBox : UInt8
  boxIsNullable : UInt8

structure Result where
  plan : UInt8

-- @describe scalar ParserProofs.Runtime.JVMValueCoroutineReturnPlan.run
def run (input : Input) : Result :=
  let nullable := if input.hasInitialBox == 0 then none else some (input.boxIsNullable != 0)
  match planJVMValueCoroutineReturn (input.isAbstract != 0) nullable with
  | .preserve => ⟨0⟩
  | .markerThenUnbox => ⟨1⟩
  | .markerThenNullThenUnbox => ⟨2⟩

end ParserProofs.Runtime.JVMValueCoroutineReturnPlan

namespace ParserProofs.Runtime.JVMValueSemantics

open ParserProofs.JVMValueSemantics

structure Input where
  method : UInt8
  existingNonSynthetic : UInt8
  carrier : UInt8
  unsignedArray : UInt8

structure Result where
  generate : UInt8
  order : UInt8
  signature : UInt8
  policy : UInt8
  access : UInt16

private def decodeMethod : UInt8 → Method
  | 0 => .equals
  | 1 => .hashCode
  | _ => .toString

private def decodeCarrier : UInt8 → Carrier
  | 1 => .boolean
  | 2 => .int
  | 3 => .long
  | 4 => .float
  | 5 => .double
  | 6 => .byte
  | 7 => .short
  | 8 => .char
  | 9 => .uint
  | 10 => .ulong
  | 11 => .ubyte
  | 12 => .ushort
  | 13 => .string
  | 14 => .primitiveArray
  | 15 => .objectArray
  | 16 => .reference
  | _ => .invalid

private def resultCode : ResultKind → Nat
  | .boolean => 0
  | .int => 1
  | .string => 2

private def bit (enabled : Bool) (value : Nat) : Nat :=
  if enabled then value else 0

/- Bits 0-1 are the JVM result kind. Bits 2-7 record the nullable `other`
   parameter, operator flag, non-synthetic Kotlin metadata and MethodParameters
   emission exactly as the Swift classfile writer consumes them. -/
private def encodeSignature (signature : SignaturePlan) : UInt8 :=
  UInt8.ofNat (
    resultCode signature.result +
    bit signature.hasAnyParameter 4 +
    bit signature.parameterNamedOther 8 +
    bit signature.kotlinParameterNullable 16 +
    bit signature.isOperator 32 +
    bit signature.nonSynthetic 64 +
    bit signature.javaParameterMetadata 128)

private def equalityCode : EqualityPolicy → Nat
  | .direct => 1
  | .floatCompare => 2
  | .doubleCompare => 3

private def hashCode : HashPolicy → Nat
  | .primitiveArray => 1
  | .objectArray => 2
  | .primitiveSigned => 3
  | .primitiveUnsigned => 4
  | .objects => 5

private def renderCode : RenderPolicy → Nat
  | .primitiveArray => 1
  | .objectArray => 2
  | .appendBoolean => 3
  | .appendInt => 4
  | .appendLong => 5
  | .appendFloat => 6
  | .appendDouble => 7
  | .appendChar => 8
  | .appendString => 9
  | .appendObject => 10

private def encodePolicy : Policy → UInt8
  | .equality plan => UInt8.ofNat (equalityCode plan)
  | .hash plan => UInt8.ofNat (hashCode plan)
  | .render plan => UInt8.ofNat (renderCode plan)

-- @describe scalar ParserProofs.Runtime.JVMValueSemantics.run
def run (input : Input) : Result :=
  let method := decodeMethod input.method
  let decision := ParserProofs.JVMValueSemantics.decide method (input.existingNonSynthetic != 0) (decodeCarrier input.carrier) (input.unsignedArray != 0)
  { generate := if decision.generate then 1 else 0
    order := UInt8.ofNat decision.order
    signature := encodeSignature decision.signature
    policy := encodePolicy decision.policy
    access := UInt16.ofNat decision.signature.access }

theorem generated_equals_signature_encoding :
    (run ⟨0, 0, 2, 0⟩).generate = 1 ∧
    (run ⟨0, 0, 2, 0⟩).order = 0 ∧
    (run ⟨0, 0, 2, 0⟩).signature = 252 ∧
    (run ⟨0, 0, 2, 0⟩).access = 0x11 := by
  native_decide

theorem existing_member_suppresses_encoded_generation :
    (run ⟨1, 1, 2, 0⟩).generate = 0 := rfl

theorem unsigned_array_keeps_array_hash_but_renders_as_object :
    (run ⟨1, 0, 14, 1⟩).policy = 1 ∧
    (run ⟨2, 0, 14, 1⟩).policy = 10 := by
  constructor <;> rfl

end ParserProofs.Runtime.JVMValueSemantics
