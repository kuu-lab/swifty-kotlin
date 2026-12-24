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
  operation : Operation
  typeOwner : Owner
  expressionOwner : Owner
  argumentCount : UInt8
  firstArgumentIsSpread : Bool
  isExtension : Bool
  projection : Projection
  elementType : Option Element
  elementNullability : Nullability
  primitiveNullability : Nullability
  callbackShape : CallbackShape

structure Result where
  selection : Selection
  elementType : Option Element
  accumulatorType : Option NumericType
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  rejection : Rejection
  callbackRejected : Bool

-- @describe scalar ParserProofs.Runtime.JVMCollectionAggregatePlan.run
def run (input : Input) : Result :=
  let typed : ParserProofs.JVMCollectionAggregatePlan.Input := {
    operation := input.operation
    typeOwner := input.typeOwner
    expressionOwner := input.expressionOwner
    argumentCount := input.argumentCount.toNat
    firstArgumentIsSpread := input.firstArgumentIsSpread
    isExtension := input.isExtension
    projection := input.projection
    elementType := input.elementType
    elementNullability := input.elementNullability
    primitiveNullability := input.primitiveNullability
    callbackShape := input.callbackShape
  }
  let result := ParserProofs.JVMCollectionAggregatePlan.plan typed
  {
    selection := result.selection
    elementType := result.elementType
    accumulatorType := result.accumulatorType
    usesCounter := result.usesCounter
    emptyAverageIsNaN := result.emptyAverageIsNaN
    rejection := result.rejection
    callbackRejected := result.callbackRejected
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

namespace ParserProofs.Runtime.JVMEnumEntryDefaultArguments

structure Input where
  masks : Array UInt64

structure Result where
  needed : Bool

-- @describe word ParserProofs.Runtime.JVMEnumEntryDefaultArguments.run
def run (input : Input) : Result :=
  ⟨ParserProofs.JVMEnumEntryInitialization.needsDefaultArguments (input.masks.map UInt64.toUInt32)⟩

end ParserProofs.Runtime.JVMEnumEntryDefaultArguments

namespace ParserProofs.Runtime.JVMEnumEntryInitialization

structure Input where
  declared : Array UInt64
  owner : UInt64
  name : UInt64
  bodyOwner : Option UInt64
  bodyName : Option UInt64
  bound : Option UInt64
  primary : Option UInt64

structure Result where
  constructor : Option UInt64
  usesEntryClass : Bool

-- @describe word ParserProofs.Runtime.JVMEnumEntryInitialization.run
def run (input : Input) : Result :=
  match ParserProofs.JVMEnumEntryInitialization.plan input.owner input.name
      input.bodyOwner input.bodyName input.bound input.primary input.declared with
  | none => ⟨none, false⟩
  | some result => ⟨some result.constructor, result.usesEntryClass⟩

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
  receiverType : ReceiverType
  isCharRangeExpr : Bool
  isUnsignedRangeExpr : Bool
  isRangeExpr : Bool
  resolvedLong : Bool
  literalType : LiteralType
  valueType : ValueType
  valueBits : UInt64

structure Result where
  progression : Option Progression
  argumentAction : Option ArgumentAction

-- @describe scalar ParserProofs.Runtime.JVMRangeStepPlan.run
def run (input : Input) : Result :=
  let receiver : Receiver := ⟨
    input.receiverType,
    input.isCharRangeExpr,
    input.isUnsignedRangeExpr,
    input.isRangeExpr,
    input.resolvedLong
  ⟩
  match plan receiver input.literalType input.valueType input.valueBits with
  | some result => ⟨some result.progression, some result.argumentAction⟩
  | none => ⟨none, none⟩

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
  isAbstract : Bool
  initialBoxNullable : Option Bool

structure Result where
  plan : ParserProofs.JVMValueCoroutineReturnPlan

-- @describe scalar ParserProofs.Runtime.JVMValueCoroutineReturnPlan.run
def run (input : Input) : Result :=
  ⟨planJVMValueCoroutineReturn input.isAbstract input.initialBoxNullable⟩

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
  decide

theorem existing_member_suppresses_encoded_generation :
    (run ⟨1, 1, 2, 0⟩).generate = 0 := rfl

theorem unsigned_array_keeps_array_hash_but_renders_as_object :
    (run ⟨1, 0, 14, 1⟩).policy = 1 ∧
    (run ⟨2, 0, 14, 1⟩).policy = 10 := by
  constructor <;> rfl

end ParserProofs.Runtime.JVMValueSemantics
