import ParserProofs.CoroutineReachability
import ParserProofs.JVMNumeric
import Std

set_option warningAsError true

namespace ParserProofs.JVMBranchPatch

inductive Width where
  | short
  | wide
deriving DecidableEq

def Width.bytes : Width → Nat
  | .short => 2
  | .wide => 4

def Width.signBit : Width → Int
  | .short => 32768
  | .wide => 2147483648

abbrev Width.fits (width : Width) (delta : Int) : Prop :=
  -width.signBit ≤ delta ∧ delta < width.signBit

def relativeOffset (opcodePC targetPC : Nat) : Int :=
  (targetPC : Int) - (opcodePC : Int)

/-- The unsigned value of the big-endian operand written after the opcode. -/
def encode (width : Width) (delta : Int) : Nat :=
  (if delta < 0 then delta + 2 * width.signBit else delta).toNat

def decode (width : Width) (operand : Nat) : Int :=
  if (operand : Int) < width.signBit then operand else (operand : Int) - 2 * width.signBit

def bigEndianBytes : Nat → Nat → List Nat
  | 0, _ => []
  | count + 1, operand =>
    let place := 256 ^ count
    operand / place :: bigEndianBytes count (operand % place)

def readBigEndian : List Nat → Nat
  | [] => 0
  | byte :: rest => byte * 256 ^ rest.length + readBigEndian rest

theorem bigEndianBytes_length (count operand : Nat) :
    (bigEndianBytes count operand).length = count := by
  induction count generalizing operand with
  | zero => rfl
  | succ count ih => simp [bigEndianBytes, ih]

theorem readBigEndian_bytes (count operand : Nat) (fits : operand < 256 ^ count) :
    readBigEndian (bigEndianBytes count operand) = operand := by
  induction count generalizing operand with
  | zero =>
    simp [bigEndianBytes, readBigEndian]
    omega
  | succ count ih =>
    simp only [bigEndianBytes, readBigEndian, bigEndianBytes_length]
    rw [ih _ (Nat.mod_lt _ (Nat.pow_pos (by decide)))]
    simpa [Nat.mul_comm] using Nat.div_add_mod operand (256 ^ count)

def plan (width : Width) (codeSize opcodePC : Nat) (target : Option Nat) : Option Nat := do
  let targetPC ← target
  let delta := relativeOffset opcodePC targetPC
  if opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧ width.fits delta then
    some (encode width delta)
  else
    none

theorem encode_range (width : Width) (delta : Int) (fits : width.fits delta) :
    encode width delta < 256 ^ width.bytes := by
  cases width <;> simp [Width.fits, Width.signBit] at fits <;>
    simp [encode, Width.bytes, Width.signBit] <;> split <;> omega

theorem decode_encode (width : Width) (delta : Int) (fits : width.fits delta) :
    decode width (encode width delta) = delta := by
  cases width <;> simp [Width.fits, Width.signBit] at fits <;>
    simp [decode, encode, Width.signBit] <;> split <;> split <;> omega

theorem wide_fits_in_method (codeSize opcodePC targetPC : Nat)
    (size : codeSize ≤ 65535) (source : opcodePC < codeSize) (target : targetPC < codeSize) :
    Width.wide.fits (relativeOffset opcodePC targetPC) := by
  simp [Width.fits, Width.signBit, relativeOffset]
  omega

theorem plan_missing (width : Width) (codeSize opcodePC : Nat) :
    plan width codeSize opcodePC none = none := rfl

theorem plan_some_iff (width : Width) (codeSize opcodePC targetPC operand : Nat) :
    plan width codeSize opcodePC (some targetPC) = some operand ↔
      opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧
      width.fits (relativeOffset opcodePC targetPC) ∧
      operand = encode width (relativeOffset opcodePC targetPC) := by
  change (if _ then _ else _) = _ ↔ _
  split
  · rename_i valid
    simp only [Option.some.injEq]
    exact ⟨fun eq => ⟨valid.1, valid.2.1, valid.2.2, eq.symm⟩, fun h => h.2.2.2.symm⟩
  · rename_i invalid
    constructor
    · intro impossible
      contradiction
    · intro h
      exact (invalid ⟨h.1, h.2.1, h.2.2.1⟩).elim

theorem plan_reaches_target (width : Width) (codeSize opcodePC targetPC operand : Nat)
    (planned : plan width codeSize opcodePC (some targetPC) = some operand) :
    opcodePC + 1 + width.bytes ≤ codeSize ∧ targetPC < codeSize ∧
    operand < 256 ^ width.bytes ∧
    (opcodePC : Int) + decode width (readBigEndian (bigEndianBytes width.bytes operand)) = targetPC := by
  obtain ⟨source, target, fits, rfl⟩ := (plan_some_iff ..).mp planned
  have range := encode_range width _ fits
  refine ⟨source, target, range, ?_⟩
  rw [readBigEndian_bytes _ _ range, decode_encode width _ fits]
  unfold relativeOffset
  omega

end ParserProofs.JVMBranchPatch

namespace ParserProofs.JVMCollectionAggregatePlan

open ParserProofs.JVMAggregateNumeric

inductive Operation where
  | unknown | sum | average | runningReduce
  deriving DecidableEq, Repr

/-- Owners are the exact JVM reference owners used by the production builder.
    Range owners are distinct because only average is an intrinsic there. -/
inductive Owner where
  | unavailable | iterable | collection | list | set | arrayList
  | intRange | intProgression | other
  deriving DecidableEq, Repr

inductive Projection where
  | unavailable | invariant | out | input | star
  deriving DecidableEq, Repr

inductive Nullability where
  | unknown | nonNull | nullable | platform
  deriving DecidableEq, Repr

inductive CallbackShape where
  | unavailable | binary | otherArity | notFunction
  deriving DecidableEq, Repr

inductive Selection where
  | none | runningReduce | numericAggregate
  deriving DecidableEq, Repr

inductive Rejection where
  | none | unsupportedOperation | invalidArgumentCount | spreadArgument
  | unsupportedOwner | extensionCall | missingElementType | rejectedProjection
  | nullableElement | nonPrimitiveElement | unsupportedElementType
  deriving DecidableEq, Repr

structure Input where
  operation : Operation
  typeOwner : Owner
  expressionOwner : Owner
  argumentCount : Nat
  firstArgumentIsSpread : Bool
  isExtension : Bool
  projection : Projection
  elementType : Option Element
  elementNullability : Nullability
  primitiveNullability : Nullability
  callbackShape : CallbackShape
  deriving DecidableEq, Repr

structure Plan where
  selection : Selection
  elementType : Option Element
  accumulatorType : Option NumericType
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  rejection : Rejection
  callbackRejected : Bool
  deriving DecidableEq, Repr

def reject (reason : Rejection) : Plan := {
  selection := .none
  elementType := none
  accumulatorType := none
  usesCounter := false
  emptyAverageIsNaN := false
  rejection := reason
  callbackRejected := false
}

def isIterableOwner : Owner → Bool
  | .iterable | .collection | .list | .set | .arrayList => true
  | .unavailable | .intRange | .intProgression | .other => false

def isIntRangeOwner : Owner → Bool
  | .intRange | .intProgression => true
  | .unavailable | .iterable | .collection | .list | .set | .arrayList | .other => false

def acceptsNumericOwner (operation : Operation) (owner : Owner) : Bool :=
  isIterableOwner owner || (operation == .average && isIntRangeOwner owner)

def numericSelection (element : Element) (numeric : NumericPlan) : Plan := {
  selection := .numericAggregate
  elementType := some element
  accumulatorType := some numeric.accumulatorType
  usesCounter := numeric.usesCounter
  emptyAverageIsNaN := numeric.emptyAverageIsNaN
  rejection := .none
  callbackRejected := false
}

def runningReducePlan (input : Input) : Plan :=
  if input.argumentCount != 1 then
    reject .invalidArgumentCount
  else if input.firstArgumentIsSpread then
    reject .spreadArgument
  else if !isIterableOwner input.typeOwner then
    reject .unsupportedOwner
  else if input.isExtension then
    reject .extensionCall
  else {
    selection := .runningReduce
    elementType := none
    accumulatorType := none
    usesCounter := false
    emptyAverageIsNaN := false
    rejection := .none
    callbackRejected := input.callbackShape != .binary
  }

def projectedNumericPlan (operation : Operation) (input : Input) : Plan :=
  match input.projection with
  | .unavailable => reject .missingElementType
  | .input | .star => reject .rejectedProjection
  | .invariant | .out =>
    if input.elementNullability != .nonNull then
      reject .nullableElement
    else match input.elementType with
    | none => reject .nonPrimitiveElement
    | some element =>
      if input.primitiveNullability != .nonNull then
        reject .nullableElement
      else match numericPlan (operation == .average) element with
      | none => reject .unsupportedElementType
      | some numeric => numericSelection element numeric

def numericAggregatePlan (operation : Operation) (input : Input) : Plan :=
  if input.argumentCount != 0 then
    reject .invalidArgumentCount
  else if !acceptsNumericOwner operation input.expressionOwner then
    reject .unsupportedOwner
  else if isIntRangeOwner input.expressionOwner then
    -- The owner gate above has already restricted this branch to average.
    match numericPlan true .int with
    | none => reject .unsupportedElementType
    | some numeric => numericSelection .int numeric
  else
    projectedNumericPlan operation input

def plan (input : Input) : Plan :=
  match input.operation with
  | .unknown => reject .unsupportedOperation
  | .runningReduce => runningReducePlan input
  | .sum | .average => numericAggregatePlan input.operation input

def validNumericInput : Input := {
  operation := .sum
  typeOwner := .unavailable
  expressionOwner := .iterable
  argumentCount := 0
  firstArgumentIsSpread := false
  isExtension := false
  projection := .invariant
  elementType := some .int
  elementNullability := .nonNull
  primitiveNullability := .nonNull
  callbackShape := .unavailable
}

def validRunningReduceInput : Input := {
  validNumericInput with
    operation := .runningReduce
    typeOwner := .iterable
    expressionOwner := .unavailable
    argumentCount := 1
    callbackShape := .binary
}

theorem iterable_int_sum_selects_int_accumulator :
    (plan validNumericInput).selection = .numericAggregate ∧
    (plan validNumericInput).elementType = some .int ∧
    (plan validNumericInput).accumulatorType = some .int ∧
    (plan validNumericInput).usesCounter = false := by
  native_decide

theorem collection_short_sum_widens_to_int :
    (plan { validNumericInput with expressionOwner := .collection, elementType := some .short }).accumulatorType =
      some .int := by
  native_decide

theorem collection_ubyte_sum_accumulates_in_uint :
    (plan { validNumericInput with elementType := some .ubyte }).accumulatorType = some .uint ∧
    (plan { validNumericInput with elementType := some .ushort }).accumulatorType = some .uint := by
  native_decide

theorem average_uses_double_counter_and_empty_nan :
    let averageInput := { validNumericInput with operation := .average, elementType := some .long }
    (plan averageInput).accumulatorType = some .double ∧
    (plan averageInput).usesCounter = true ∧
    (plan averageInput).emptyAverageIsNaN = true := by
  native_decide

theorem int_range_average_uses_int_elements :
    let rangeInput := { validNumericInput with
      operation := .average
      expressionOwner := .intRange
      projection := .unavailable
      elementType := none
    }
    (plan rangeInput).selection = .numericAggregate ∧
    (plan rangeInput).elementType = some .int ∧
    (plan rangeInput).accumulatorType = some .double := by
  native_decide

theorem int_range_sum_is_not_this_intrinsic :
    (plan { validNumericInput with expressionOwner := .intRange }).rejection = .unsupportedOwner := by
  native_decide

theorem projections_and_element_types_reject_in_production_order :
    (plan { validNumericInput with projection := .input }).rejection = .rejectedProjection ∧
    (plan { validNumericInput with projection := .star }).rejection = .rejectedProjection ∧
    (plan { validNumericInput with elementNullability := .nullable }).rejection = .nullableElement ∧
    (plan { validNumericInput with elementType := none }).rejection = .nonPrimitiveElement ∧
    (plan { validNumericInput with elementType := some .char }).rejection = .unsupportedElementType := by
  native_decide

theorem running_reduce_selection_and_callback_shape :
    (plan validRunningReduceInput).selection = .runningReduce ∧
    (plan validRunningReduceInput).callbackRejected = false ∧
    (plan { validRunningReduceInput with callbackShape := .otherArity }).callbackRejected = true ∧
    (plan { validRunningReduceInput with callbackShape := .notFunction }).callbackRejected = true := by
  native_decide

theorem running_reduce_rejections :
    (plan { validRunningReduceInput with argumentCount := 0 }).rejection = .invalidArgumentCount ∧
    (plan { validRunningReduceInput with firstArgumentIsSpread := true }).rejection = .spreadArgument ∧
    (plan { validRunningReduceInput with typeOwner := .intRange }).rejection = .unsupportedOwner ∧
    (plan { validRunningReduceInput with isExtension := true }).rejection = .extensionCall := by
  native_decide

end ParserProofs.JVMCollectionAggregatePlan

namespace ParserProofs.JVMDataObjectSynthesis

structure Nominal where
  methods : List (Nat × Bool)
  parents : List Nat

def declaration (method : Nat) (nominal : Nominal) : Option Bool :=
  (nominal.methods.find? fun decl => decl.1 == method).map Prod.snd

def searchGraph (method : Nat) (nominals : Array Nominal) : CoroutineReachability.Graph :=
  nominals.map fun nominal =>
    match declaration method nominal with
    | some _ => []
    | none => nominal.parents

def shouldSynthesize (method : Nat) (nominals : Array Nominal) : Bool :=
  !(CoroutineReachability.blockOrder (searchGraph method nominals)).any fun index =>
    (nominals[index]?.bind (declaration method)) == some true

theorem search_stops_at_declaration (method : Nat) (nominals : Array Nominal)
    (index : Nat) (bound : index < nominals.size) (isFinal : Bool)
    (found : declaration method nominals[index] = some isFinal) :
    (searchGraph method nominals)[index]? = some [] := by
  simp [searchGraph, bound, found]

theorem no_synthesis_iff_reachable_final (method : Nat) (nominals : Array Nominal) :
    shouldSynthesize method nominals = false ↔ ∃ index,
      CoroutineReachability.Reachable (searchGraph method nominals) index ∧
      nominals[index]?.bind (declaration method) = some true := by
  simp [shouldSynthesize, List.any_eq_true, CoroutineReachability.mem_blockOrder]

end ParserProofs.JVMDataObjectSynthesis

namespace ParserProofs.JVMEnumEntryInitialization

structure EntryPlan where
  constructor : UInt64
  usesEntryClass : Bool
  deriving DecidableEq

def plan (enumOwner entryName : UInt64) (bodyOwner bodyName bound primary : Option UInt64)
    (declared : Array UInt64) : Option EntryPlan := do
  let constructor ← bound.orElse (fun _ => primary)
  if declared.contains constructor then
    some ⟨constructor, bodyOwner == some enumOwner && bodyName == some entryName⟩
  else
    none

def needsDefaultArguments (masks : Array UInt32) : Bool :=
  masks.any (· != 0)

theorem boundConstructor {owner name bound : UInt64} {bodyOwner bodyName primary : Option UInt64}
    {declared : Array UInt64} (declaredHere : declared.contains bound = true) :
    plan owner name bodyOwner bodyName (some bound) primary declared =
      some ⟨bound, bodyOwner == some owner && bodyName == some name⟩ := by
  have membership : bound ∈ declared := by simpa using declaredHere
  simp [plan, Option.orElse, membership]

theorem foreignBindingDoesNotFallBack {owner name bound : UInt64} {bodyOwner bodyName primary : Option UInt64}
    {declared : Array UInt64} (foreign : declared.contains bound = false) :
    plan owner name bodyOwner bodyName (some bound) primary declared = none := by
  have membership : bound ∉ declared := by simpa using foreign
  simp [plan, Option.orElse, membership]

theorem primaryFallback {owner name primary : UInt64} {bodyOwner bodyName : Option UInt64}
    {declared : Array UInt64} (declaredHere : declared.contains primary = true) :
    plan owner name bodyOwner bodyName none (some primary) declared =
      some ⟨primary, bodyOwner == some owner && bodyName == some name⟩ := by
  have membership : primary ∈ declared := by simpa using declaredHere
  simp [plan, Option.orElse, membership]

theorem defaultsExactlyWhenMaskIsNonzero (masks : Array UInt32) :
    needsDefaultArguments masks = true ↔ ∃ mask ∈ masks, mask ≠ 0 := by
  rw [needsDefaultArguments, Array.any_eq_true]
  constructor
  · rintro ⟨i, h, nonzero⟩
    exact ⟨masks[i], Array.getElem_mem h, by simpa using nonzero⟩
  · rintro ⟨mask, membership, nonzero⟩
    obtain ⟨i, h, rfl⟩ := Array.mem_iff_getElem.mp membership
    exact ⟨i, h, by simpa using nonzero⟩

end ParserProofs.JVMEnumEntryInitialization

namespace ParserProofs.JVMFinalizerPlan

private def exitsFrame (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat)
    (index : Nat) : Bool :=
  (leavingLoop.all fun depth => decide (depth ≤ loopDepths[index]!)) &&
    (leavingInline.all fun depth => decide (depth ≤ index))

def exitedFinalizerIndices (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat) :
    List Nat :=
  (List.range loopDepths.size).reverse.takeWhile (exitsFrame loopDepths leavingLoop leavingInline)

theorem exitedFinalizerIndices_prefix (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat) :
    exitedFinalizerIndices loopDepths leavingLoop leavingInline <+: (List.range loopDepths.size).reverse :=
  List.takeWhile_prefix _

def liveFinalizerRegions (regionDepth : Nat) (activeStarts : Array Bool) : List Nat :=
  (List.range activeStarts.size).filter fun index => decide (regionDepth ≤ index) && activeStarts[index]!

theorem mem_liveFinalizerRegions_iff {regionDepth index : Nat} {activeStarts : Array Bool} :
    index ∈ liveFinalizerRegions regionDepth activeStarts ↔
      index < activeStarts.size ∧ regionDepth ≤ index ∧ activeStarts[index]! = true := by
  simp [liveFinalizerRegions]

end ParserProofs.JVMFinalizerPlan

namespace ParserProofs.JVMRangeStepPlan

inductive ReceiverType where
  | other
  | intRange
  | intProgression
  | longRange
  | longProgression
  | charRange
  | charProgression
  deriving DecidableEq

inductive Progression where
  | int
  | long
  | char
  deriving DecidableEq

inductive StepType where
  | int
  | long
  deriving DecidableEq

inductive ValueType where
  | other
  | int
  | long
  deriving DecidableEq

inductive LiteralType where
  | other
  | int
  | long
  deriving DecidableEq

inductive ArgumentAction where
  | convert
  | intLiteralAsInt
  | intLiteralAsLong
  | longLiteralAsLong
  | intLiteralOutOfRange
  | longLiteralRequiresLong
  | valueRequiresInt
  | valueRequiresLong
  deriving DecidableEq

structure Receiver where
  receiverType : ReceiverType
  isCharRangeExpr : Bool
  isUnsignedRangeExpr : Bool
  isRangeExpr : Bool
  resolvedLong : Bool
  deriving DecidableEq

structure Plan where
  progression : Progression
  stepType : StepType
  argumentAction : ArgumentAction
  deriving DecidableEq

def selectProgression (receiver : Receiver) : Option Progression :=
  match receiver.receiverType with
  | .intRange | .intProgression => some .int
  | .longRange | .longProgression => some .long
  | .charRange | .charProgression => some .char
  | .other =>
    if receiver.isCharRangeExpr then some .char
    else if receiver.isUnsignedRangeExpr then none
    else if receiver.isRangeExpr then some (if receiver.resolvedLong then .long else .int)
    else none

def progressionStepType : Progression → StepType
  | .long => .long
  | .int | .char => .int

def fitsInt32 (bits : UInt64) : Bool :=
  let highBits := bits >>> 31
  highBits == 0 || highBits == 0x1FFFFFFFF

def selectArgumentAction
    (stepType : StepType)
    (literalType : LiteralType)
    (valueType : ValueType)
    (valueBits : UInt64) : ArgumentAction :=
  match literalType, stepType with
  | .int, .long => .intLiteralAsLong
  | .int, .int => if fitsInt32 valueBits then .intLiteralAsInt else .intLiteralOutOfRange
  | .long, .long => .longLiteralAsLong
  | .long, .int => .longLiteralRequiresLong
  | .other, .int =>
    if valueType == .int then .convert else .valueRequiresInt
  | .other, .long =>
    if valueType == .long then .convert else .valueRequiresLong

def plan
    (receiver : Receiver)
    (literalType : LiteralType)
    (valueType : ValueType)
    (valueBits : UInt64) : Option Plan :=
  match selectProgression receiver with
  | none => none
  | some progression =>
    let stepType := progressionStepType progression
    some ⟨progression, stepType, selectArgumentAction stepType literalType valueType valueBits⟩

theorem typed_receiver_precedes_expression_hints :
    selectProgression ⟨.intRange, true, true, true, true⟩ = some .int ∧
    selectProgression ⟨.longProgression, false, true, true, false⟩ = some .long ∧
    selectProgression ⟨.charRange, false, false, false, false⟩ = some .char := by
  decide

theorem expression_hints_choose_supported_progressions :
    selectProgression ⟨.other, true, false, true, false⟩ = some .char ∧
    selectProgression ⟨.other, false, false, true, true⟩ = some .long ∧
    selectProgression ⟨.other, false, false, true, false⟩ = some .int ∧
    selectProgression ⟨.other, false, true, true, true⟩ = none ∧
    selectProgression ⟨.other, false, false, false, false⟩ = none := by
  decide

theorem int_literal_range_is_signed_32_bit :
    fitsInt32 0x000000007FFFFFFF &&
    fitsInt32 0xFFFFFFFF80000000 &&
    !fitsInt32 0x0000000080000000 &&
    !fitsInt32 0xFFFFFFFF7FFFFFFF := by
  decide

theorem integer_literal_and_value_argument_actions :
    selectArgumentAction .int .int .int 0x000000007FFFFFFF = .intLiteralAsInt ∧
    selectArgumentAction .int .int .int 0x0000000080000000 = .intLiteralOutOfRange ∧
    selectArgumentAction .int .long .other 0 = .longLiteralRequiresLong ∧
    selectArgumentAction .long .long .other 0 = .longLiteralAsLong ∧
    selectArgumentAction .long .int .other 0x0000000080000000 = .intLiteralAsLong ∧
    selectArgumentAction .int .other .int 0 = .convert ∧
    selectArgumentAction .int .other .long 0 = .valueRequiresInt ∧
    selectArgumentAction .long .other .int 0 = .valueRequiresLong ∧
    selectArgumentAction .long .other .long 0 = .convert ∧
    selectArgumentAction .int .other .other 0 = .valueRequiresInt := by
  decide

end ParserProofs.JVMRangeStepPlan

namespace ParserProofs.JVMSequenceAggregatePlan

/- Element tags follow JVMSequenceAggregateElementKind; result tags follow
JVMSequenceAggregateNumericType in the Swift adapter. -/
structure Plan where
  resultType : UInt8
  accumulatorType : UInt8
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  deriving DecidableEq, Repr

def sumResultType (elementType : UInt8) : Option UInt8 :=
  match elementType with
  | 1 | 2 | 3 => some 1
  | 4 => some 2
  | 5 => some 3
  | 6 => some 4
  | 7 | 8 | 9 => some 5
  | 10 => some 6
  | _ => none

def plan (operation projection elementType : UInt8) : Option Plan :=
  if projection != 1 then none
  else match operation with
  | 1 => do
      let resultType ← sumResultType elementType
      return {
        resultType := resultType
        accumulatorType := resultType
        usesCounter := false
        emptyAverageIsNaN := false
      }
  | 2 =>
      if elementType >= 1 && elementType <= 6 then
        some {
          resultType := 4
          accumulatorType := 4
          usesCounter := true
          emptyAverageIsNaN := true
        }
      else none
  | _ => none

end ParserProofs.JVMSequenceAggregatePlan

namespace ParserProofs.JVMSequenceBuilderResolution

/-- One visibility-filtered candidate as observed by Swift Sema. Only scalar
facts cross the ABI; scope construction and visibility filtering stay in Swift. -/
structure Candidate where
  hasSymbol : Bool
  isFunction : Bool
  isResidualStdlib : Bool
  isSynthetic : Bool
  name : Nat
  fqNameCount : Nat
  fqName0 : Nat
  fqName1 : Nat
  fqName2 : Nat
deriving DecidableEq, Repr

/-- JVM builder-selection inputs that are independent of the candidate list. -/
structure Environment where
  requiresResolvedLibraryCalls : Bool
  hasName : Bool
  localShadowed : Bool
  kotlin : Nat
  sequences : Nat
  sequenceName : Nat
  iteratorName : Nat
deriving DecidableEq, Repr

structure ScanState where
  selection : Option Nat
  rejected : Bool
deriving DecidableEq, Repr

def initialScanState : ScanState := ⟨none, false⟩

def matchesStdlibBuilderFQName (env : Environment) (candidate : Candidate) : Bool :=
  candidate.fqNameCount == 3
    && candidate.fqName0 == env.kotlin
    && candidate.fqName1 == env.sequences
    && (candidate.fqName2 == env.sequenceName || candidate.fqName2 == env.iteratorName)

/-- One left-to-right scan step. A user-defined non-synthetic function, or two
accepted stdlib builders with different symbols, rejects the builder interception. -/
def scanStep (env : Environment) (state : ScanState) (candidate : Candidate) : ScanState :=
  if state.rejected || !candidate.hasSymbol || !candidate.isFunction then
    state
  else if candidate.isResidualStdlib && matchesStdlibBuilderFQName env candidate then
    match state.selection with
    | none => { state with selection := some candidate.name, rejected := false }
    | some existing =>
      if existing == candidate.name then
        state
      else
        { state with rejected := true }
  else if !candidate.isResidualStdlib && !candidate.isSynthetic then
    { state with rejected := true }
  else
    state

/-- Fold candidates in source order and stop as soon as `scanStep` rejects. -/
def scanLoop (env : Environment) (state : ScanState) : List Candidate → ScanState
  | [] => state
  | candidate :: rest =>
    let next := scanStep env state candidate
    if next.rejected then
      next
    else
      scanLoop env next rest

def scan (env : Environment) (candidates : List Candidate) : ScanState :=
  scanLoop env initialScanState candidates

/-- The complete JVM sequence-builder name decision. The result is the selected
interned-name identifier; rejection and absence both mean no interception. -/
def resolve (env : Environment) (candidates : List Candidate) : Option Nat :=
  if env.requiresResolvedLibraryCalls && env.hasName && !env.localShadowed then
    let final := scan env candidates
    if final.rejected then none else final.selection
  else
    none

theorem scanLoop_stops_after_rejection (env : Environment) (state : ScanState) (candidates : List Candidate)
    (rejected : state.rejected = true) :
    scanLoop env state candidates = state := by
  cases candidates with
  | nil => rfl
  | cons candidate rest =>
    simp [scanLoop, scanStep, rejected]

theorem scanStep_ignores_missing_or_nonfunction (env : Environment) (state : ScanState) (candidate : Candidate)
    (ignored : state.rejected = true ∨ candidate.hasSymbol = false ∨ candidate.isFunction = false) :
    scanStep env state candidate = state := by
  unfold scanStep
  cases ignored with
  | inl rejected => simp [rejected]
  | inr tail =>
    cases tail with
    | inl missing => simp [missing]
    | inr nonfunction => simp [nonfunction]

theorem scanStep_user_function_rejects (env : Environment) (state : ScanState) (candidate : Candidate)
    (active : state.rejected = false) (hasSymbol : candidate.hasSymbol = true)
    (isFunction : candidate.isFunction = true) (notStdlib : candidate.isResidualStdlib = false)
    (notSynthetic : candidate.isSynthetic = false) :
    (scanStep env state candidate).rejected = true := by
  simp [scanStep, active, hasSymbol, isFunction, notStdlib, notSynthetic]

theorem resolve_requires_library_mode (env : Environment) (candidates : List Candidate)
    (disabled : env.requiresResolvedLibraryCalls = false) :
    resolve env candidates = none := by
  simp [resolve, disabled]

theorem resolve_requires_a_name (env : Environment) (candidates : List Candidate)
    (missing : env.hasName = false) :
    resolve env candidates = none := by
  simp [resolve, missing]

theorem resolve_local_shadow_disables_interception (env : Environment) (candidates : List Candidate)
    (shadowed : env.localShadowed = true) :
    resolve env candidates = none := by
  simp [resolve, shadowed]

theorem resolve_empty_candidates_selects_nothing (env : Environment) :
    resolve env [] = none := by
  by_cases gate : env.requiresResolvedLibraryCalls && env.hasName && !env.localShadowed
  · simp [resolve, gate, scan, scanLoop, initialScanState]
  · simp [resolve, gate]

private def fixtureEnv : Environment :=
  { requiresResolvedLibraryCalls := true
    hasName := true
    localShadowed := false
    kotlin := 10
    sequences := 20
    sequenceName := 30
    iteratorName := 31 }

private def stdlibCandidate (name terminal : Nat) : Candidate :=
  { hasSymbol := true
    isFunction := true
    isResidualStdlib := true
    isSynthetic := false
    name := name
    fqNameCount := 3
    fqName0 := 10
    fqName1 := 20
    fqName2 := terminal }

theorem resolve_accepts_sequence_and_iterator_factories :
    resolve fixtureEnv [stdlibCandidate 40 30] = some 40
    ∧ resolve fixtureEnv [stdlibCandidate 41 31] = some 41 := by
  native_decide

theorem resolve_rejects_conflicting_factory_names :
    resolve fixtureEnv [stdlibCandidate 40 30, stdlibCandidate 41 30] = none := by
  native_decide

theorem resolve_accepts_repeated_factory_name :
    resolve fixtureEnv [stdlibCandidate 40 30, stdlibCandidate 40 31] = some 40 := by
  native_decide

theorem resolve_rejects_non_synthetic_user_candidate_before_later_stdlib_candidate :
    resolve fixtureEnv [
      { hasSymbol := true
        isFunction := true
        isResidualStdlib := false
        isSynthetic := false
        name := 50
        fqNameCount := 3
        fqName0 := 10
        fqName1 := 20
        fqName2 := 30 },
      stdlibCandidate 40 30
    ] = none := by
  native_decide

theorem resolve_ignores_synthetic_user_and_nonfunction_candidates :
    resolve fixtureEnv [
      { hasSymbol := true
        isFunction := true
        isResidualStdlib := false
        isSynthetic := true
        name := 50
        fqNameCount := 0
        fqName0 := 0
        fqName1 := 0
        fqName2 := 0 },
      { hasSymbol := true
        isFunction := false
        isResidualStdlib := false
        isSynthetic := false
        name := 51
        fqNameCount := 0
        fqName0 := 0
        fqName1 := 0
        fqName2 := 0 },
      stdlibCandidate 40 30
    ] = some 40 := by
  native_decide

end ParserProofs.JVMSequenceBuilderResolution

namespace ParserProofs.JVMStringFormat

/-- Wire status values for the typed String.format plan response. -/
def statusNotApplicable : Nat := 0
def statusApplicable : Nat := 1
def statusMalformed : Nat := 2

/-- Numeric tags used by the typed word encoding of evaluation steps. -/
def stepTagReceiver : Nat := 1
def stepTagFormat : Nat := 2
def stepTagValue : Nat := 3
def stepTagSpread : Nat := 4
def stepTagSnapshot : Nat := 5
def stepTagPack : Nat := 6
def stepTagCall : Nat := 7

/-- The call-site facts needed to recognize kotlin.String.Companion.format.
    Names and parent segments are interner IDs; Lean compares the IDs rather
    than a precomputed boolean so the exact-owner decision stays authoritative. -/
structure CallShape where
  symbolName : Nat
  formatName : Nat
  parentSegmentCount : Nat
  parentFirst : Nat
  parentSecond : Nat
  parentThird : Nat
  kotlinName : Nat
  stringName : Nat
  companionName : Nat
  argumentCount : Nat
  deriving Repr, DecidableEq

def parentIsStringCompanion (shape : CallShape) : Bool :=
  shape.parentSegmentCount == 3 &&
    shape.parentFirst == shape.kotlinName &&
    shape.parentSecond == shape.stringName &&
    shape.parentThird == shape.companionName

/-- The intrinsic applies only to `format` members whose owner is exactly
    `kotlin.String.Companion` and whose call supplies the format argument. -/
def applies (shape : CallShape) : Bool :=
  shape.symbolName == shape.formatName &&
    parentIsStringCompanion shape &&
    shape.argumentCount != 0

/-- One ordered action in the evaluation plan. `value`, `spread`, and
    `snapshot` indices are zero-based positions in the vararg tail, not in the
    full argument list. -/
inductive EvaluationStep where
  | receiver
  | format
  | value (index : Nat)
  | spread (index : Nat)
  | snapshot (index : Nat)
  | pack
  | call
  deriving Repr, DecidableEq

def argumentStepsFrom (spreadFlags : List Bool) (index : Nat) : List EvaluationStep :=
  match spreadFlags with
  | [] => []
  | false :: rest => .value index :: argumentStepsFrom rest (index + 1)
  | true :: rest => .spread index :: .snapshot index :: argumentStepsFrom rest (index + 1)

private def argumentStepsFromRev : List Bool → Nat → List EvaluationStep → List EvaluationStep
  | [], _, acc => acc.reverse
  | false :: rest, index, acc =>
    argumentStepsFromRev rest (index + 1) (.value index :: acc)
  | true :: rest, index, acc =>
    argumentStepsFromRev rest (index + 1) (.snapshot index :: .spread index :: acc)

private theorem argumentStepsFromRev_eq :
    ∀ (spreadFlags : List Bool) (index : Nat) (acc : List EvaluationStep),
      argumentStepsFromRev spreadFlags index acc =
        acc.reverse ++ argumentStepsFrom spreadFlags index := by
  intro spreadFlags
  induction spreadFlags with
  | nil =>
    intro index acc
    simp [argumentStepsFromRev, argumentStepsFrom]
  | cons head rest ih =>
    intro index acc
    cases head
    · simp only [argumentStepsFromRev, argumentStepsFrom]
      rw [ih (index + 1) (.value index :: acc)]
      simp [List.reverse_cons, List.append_assoc]
    · simp only [argumentStepsFromRev, argumentStepsFrom]
      rw [ih (index + 1) (.snapshot index :: .spread index :: acc)]
      simp [List.reverse_cons, List.append_assoc]

private def argumentStepsFromTR (spreadFlags : List Bool) (index : Nat) : List EvaluationStep :=
  argumentStepsFromRev spreadFlags index []

@[csimp] private theorem argumentStepsFrom_eq_argumentStepsFromTR :
    @argumentStepsFrom = @argumentStepsFromTR := by
  funext spreadFlags index
  rw [argumentStepsFromTR, argumentStepsFromRev_eq]
  simp

/-- Receiver, format argument, vararg tail, packing, and invocation in Kotlin
    source-evaluation order. A spread argument is copied immediately after its
    own evaluation, before any later argument can mutate the source array. -/
def evaluationSteps (hasReceiver : Bool) (spreadFlags : List Bool) : List EvaluationStep :=
  (if hasReceiver then [EvaluationStep.receiver] else []) ++
    [EvaluationStep.format] ++
    argumentStepsFrom spreadFlags 0 ++
    [EvaluationStep.pack, EvaluationStep.call]

/-- The vararg portion is a sequence of either one normal-value block or an
    adjacent spread/snapshot pair with the same argument index. -/
def validArgumentBlocks : List EvaluationStep → Prop
  | [] => True
  | .value _ :: rest => validArgumentBlocks rest
  | .spread outer :: .snapshot inner :: rest =>
    outer = inner ∧ validArgumentBlocks rest
  | _ => False

theorem argumentStepsFrom_valid_blocks : ∀ (spreadFlags : List Bool) (start : Nat),
    validArgumentBlocks (argumentStepsFrom spreadFlags start) := by
  intro spreadFlags
  induction spreadFlags with
  | nil => intro start; exact True.intro
  | cons head rest ih =>
    intro start
    cases head
    · simp [argumentStepsFrom, validArgumentBlocks]
      exact ih (start + 1)
    · simp [argumentStepsFrom, validArgumentBlocks]
      exact ih (start + 1)

/-- Indices at which vararg argument expressions are evaluated. Snapshot and
    fixed epilogue steps do not evaluate source arguments and are omitted. -/
def evaluationIndices : List EvaluationStep → List Nat
  | [] => []
  | .value index :: rest => index :: evaluationIndices rest
  | .spread index :: rest => index :: evaluationIndices rest
  | _ :: rest => evaluationIndices rest

/-- Zero-based positions of all vararg arguments in source order. -/
def argumentPositions : List Bool → Nat → List Nat
  | [], _ => []
  | _ :: rest, index => index :: argumentPositions rest (index + 1)

/-- Spread snapshots do not reorder evaluation: the argument-expression steps
    are exactly the zero-based vararg positions in source order. -/
theorem argumentStepsFrom_indices : ∀ (spreadFlags : List Bool) (start : Nat),
    evaluationIndices (argumentStepsFrom spreadFlags start) = argumentPositions spreadFlags start := by
  intro spreadFlags
  induction spreadFlags with
  | nil => intro start; rfl
  | cons head rest ih =>
    intro start
    cases head
    · show start :: evaluationIndices (argumentStepsFrom rest (start + 1)) =
        start :: argumentPositions rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))
    · show start :: evaluationIndices (argumentStepsFrom rest (start + 1)) =
        start :: argumentPositions rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))

def stepTag : EvaluationStep → Nat
  | .receiver => stepTagReceiver
  | .format => stepTagFormat
  | .value _ => stepTagValue
  | .spread _ => stepTagSpread
  | .snapshot _ => stepTagSnapshot
  | .pack => stepTagPack
  | .call => stepTagCall

def stepIndex : EvaluationStep → Nat
  | .value index => index
  | .spread index => index
  | .snapshot index => index
  | _ => 0

def encodeSteps : List EvaluationStep → List Nat
  | [] => []
  | step :: rest => stepTag step :: stepIndex step :: encodeSteps rest

private def encodeStepsRev : List EvaluationStep → List Nat → List Nat
  | [], acc => acc.reverse
  | step :: rest, acc =>
    encodeStepsRev rest (stepIndex step :: stepTag step :: acc)

private theorem encodeStepsRev_eq :
    ∀ (steps : List EvaluationStep) (acc : List Nat),
      encodeStepsRev steps acc = acc.reverse ++ encodeSteps steps := by
  intro steps
  induction steps with
  | nil =>
    intro acc
    simp [encodeStepsRev, encodeSteps]
  | cons step rest ih =>
    intro acc
    simp only [encodeStepsRev, encodeSteps]
    rw [ih (stepIndex step :: stepTag step :: acc)]
    simp [List.reverse_cons, List.append_assoc]

private def encodeStepsTR (steps : List EvaluationStep) : List Nat :=
  encodeStepsRev steps []

@[csimp] private theorem encodeSteps_eq_encodeStepsTR : @encodeSteps = @encodeStepsTR := by
  funext steps
  rw [encodeStepsTR, encodeStepsRev_eq]
  simp

/-- Response layout: `[1, stepCount] + [tag, index]...` for an applicable
    intrinsic, `[0]` for a call shape owned by user or unrelated declarations. -/
def encodeDecision (applicable : Bool) (steps : List EvaluationStep) : List Nat :=
  if applicable then
    [statusApplicable, steps.length] ++ encodeSteps steps
  else
    [statusNotApplicable]

theorem exact_companion_format_is_applicable_instance :
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = true := by native_decide

theorem same_name_user_declarations_are_not_applicable_instance :
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 9, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false ∧
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 4, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false := by native_decide

theorem other_names_and_missing_format_argument_are_not_applicable_instance :
    applies {
      symbolName := 41, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false ∧
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 0
    } = false := by native_decide

theorem spread_snapshots_are_immediate_and_left_to_right_instance :
    evaluationSteps true [true, false, true] =
      [.receiver, .format,
       .spread 0, .snapshot 0,
       .value 1,
       .spread 2, .snapshot 2,
       .pack, .call] := by native_decide

theorem receiverless_normal_arguments_have_no_snapshots_instance :
    evaluationSteps false [false, false] =
      [.format, .value 0, .value 1, .pack, .call] := by native_decide

theorem encoded_plan_has_step_count_and_pairs_instance :
    encodeDecision true (evaluationSteps false [true]) =
      [1, 5, 2, 0, 4, 0, 5, 0, 6, 0, 7, 0] := by native_decide

end ParserProofs.JVMStringFormat

namespace ParserProofs

inductive JVMValueCoroutineReturnPlan where
  | preserve
  | markerThenUnbox
  | markerThenNullThenUnbox
  deriving DecidableEq

def planJVMValueCoroutineReturn (isAbstract : Bool) (initialBoxNullable : Option Bool) :
    JVMValueCoroutineReturnPlan :=
  if isAbstract then .preserve
  else match initialBoxNullable with
    | none => .preserve
    | some false => .markerThenUnbox
    | some true => .markerThenNullThenUnbox

theorem abstractJVMValueCoroutineReturnPreserves (initialBoxNullable : Option Bool) :
    planJVMValueCoroutineReturn true initialBoxNullable = .preserve := rfl

theorem absentInitialBoxPreserves (isAbstract : Bool) :
    planJVMValueCoroutineReturn isAbstract none = .preserve := by
  cases isAbstract <;> rfl

theorem nonnullInitialBoxChecksMarkerBeforeUnboxing :
    planJVMValueCoroutineReturn false (some false) = .markerThenUnbox := rfl

theorem nullableInitialBoxChecksMarkerAndNullBeforeUnboxing :
    planJVMValueCoroutineReturn false (some true) = .markerThenNullThenUnbox := rfl

end ParserProofs

namespace ParserProofs.JVMValueSemantics

inductive Method where
  | equals
  | hashCode
  | toString
  deriving DecidableEq, Repr

inductive Carrier where
  | invalid
  | boolean
  | int
  | long
  | float
  | double
  | byte
  | short
  | char
  | uint
  | ulong
  | ubyte
  | ushort
  | string
  | primitiveArray
  | objectArray
  | reference
  deriving DecidableEq, Repr

inductive ResultKind where
  | boolean
  | int
  | string
  deriving DecidableEq, Repr

inductive EqualityPolicy where
  | direct
  | floatCompare
  | doubleCompare
  deriving DecidableEq, Repr

inductive HashPolicy where
  | primitiveArray
  | objectArray
  | primitiveSigned
  | primitiveUnsigned
  | objects
  deriving DecidableEq, Repr

inductive RenderPolicy where
  | primitiveArray
  | objectArray
  | appendBoolean
  | appendInt
  | appendLong
  | appendFloat
  | appendDouble
  | appendChar
  | appendString
  | appendObject
  deriving DecidableEq, Repr

inductive Policy where
  | equality (plan : EqualityPolicy)
  | hash (plan : HashPolicy)
  | render (plan : RenderPolicy)
  deriving DecidableEq, Repr

structure SignaturePlan where
  result : ResultKind
  hasAnyParameter : Bool
  parameterNamedOther : Bool
  kotlinParameterNullable : Bool
  isOperator : Bool
  nonSynthetic : Bool
  javaParameterMetadata : Bool
  access : Nat
  deriving DecidableEq, Repr

structure Decision where
  generate : Bool
  order : Nat
  signature : SignaturePlan
  policy : Policy
  deriving DecidableEq, Repr

def rank : Method → Nat
  | .equals => 0
  | .hashCode => 1
  | .toString => 2

def methodOrder : List Method := [.equals, .hashCode, .toString]

def signature : Method → SignaturePlan
  | .equals =>
    { result := .boolean
      hasAnyParameter := true
      parameterNamedOther := true
      kotlinParameterNullable := true
      isOperator := true
      nonSynthetic := true
      javaParameterMetadata := true
      access := 0x11 }
  | .hashCode =>
    { result := .int
      hasAnyParameter := false
      parameterNamedOther := false
      kotlinParameterNullable := false
      isOperator := false
      nonSynthetic := true
      javaParameterMetadata := false
      access := 0x11 }
  | .toString =>
    { result := .string
      hasAnyParameter := false
      parameterNamedOther := false
      kotlinParameterNullable := false
      isOperator := false
      nonSynthetic := true
      javaParameterMetadata := false
      access := 0x11 }

def equalityPolicy : Carrier → EqualityPolicy
  | .float => .floatCompare
  | .double => .doubleCompare
  | _ => .direct

def hashPolicy : Carrier → HashPolicy
  | .primitiveArray => .primitiveArray
  | .objectArray => .objectArray
  | .uint | .ulong | .ubyte | .ushort => .primitiveUnsigned
  | .boolean | .int | .long | .float | .double | .byte | .short | .char => .primitiveSigned
  | _ => .objects

def renderPolicy (carrier : Carrier) (unsignedArray : Bool) : RenderPolicy :=
  if !unsignedArray && carrier = .primitiveArray then .primitiveArray
  else if !unsignedArray && carrier = .objectArray then .objectArray
  else match carrier with
    | .boolean => .appendBoolean
    | .byte | .short | .int => .appendInt
    | .long => .appendLong
    | .float => .appendFloat
    | .double => .appendDouble
    | .char => .appendChar
    | .string => .appendString
    | _ => .appendObject

def policy (method : Method) (carrier : Carrier) (unsignedArray : Bool) : Policy :=
  match method with
  | .equals => .equality (equalityPolicy carrier)
  | .hashCode => .hash (hashPolicy carrier)
  | .toString => .render (renderPolicy carrier unsignedArray)

def decide (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) : Decision :=
  { generate := !existingNonSynthetic
    order := rank method
    signature := signature method
    policy := policy method carrier unsignedArray }

theorem canonical_method_order : methodOrder.map rank = [0, 1, 2] := rfl

theorem decision_order_is_method_rank
    (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method existingNonSynthetic carrier unsignedArray).order = rank method := rfl

theorem generation_is_missing_method_complement
    (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method existingNonSynthetic carrier unsignedArray).generate = !existingNonSynthetic := rfl

theorem existing_non_synthetic_method_suppresses_generation
    (method : Method) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method true carrier unsignedArray).generate = false := rfl

theorem synthetic_only_method_does_not_suppress_generation
    (method : Method) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method false carrier unsignedArray).generate = true := rfl

theorem equals_metadata :
    (signature .equals).result = .boolean ∧
    (signature .equals).hasAnyParameter = true ∧
    (signature .equals).parameterNamedOther = true ∧
    (signature .equals).kotlinParameterNullable = true ∧
    (signature .equals).isOperator = true ∧
    (signature .equals).javaParameterMetadata = true ∧
    (signature .equals).access = 0x11 := by
  simp [signature]

theorem parameterless_metadata (method : Method) (h : method = .hashCode ∨ method = .toString) :
    (signature method).hasAnyParameter = false ∧
    (signature method).parameterNamedOther = false ∧
    (signature method).isOperator = false ∧
    (signature method).javaParameterMetadata = false ∧
    (signature method).access = 0x11 := by
  cases h <;> subst method <;> simp [signature]

theorem float_equality_uses_float_compare :
    equalityPolicy .float = .floatCompare := rfl

theorem double_equality_uses_double_compare :
    equalityPolicy .double = .doubleCompare := rfl

theorem non_floating_equality_is_direct (carrier : Carrier)
    (notFloat : carrier ≠ .float) (notDouble : carrier ≠ .double) :
    equalityPolicy carrier = .direct := by
  cases carrier <;> simp [equalityPolicy] at notFloat notDouble ⊢

theorem array_hash_policy_exact (carrier : Carrier) :
    (hashPolicy carrier = .primitiveArray ↔ carrier = .primitiveArray) ∧
    (hashPolicy carrier = .objectArray ↔ carrier = .objectArray) := by
  cases carrier <;> simp [hashPolicy]

def isUnsignedScalar : Carrier → Bool
  | .uint | .ulong | .ubyte | .ushort => true
  | _ => false

theorem unsigned_scalars_hash_with_unsigned_impl (carrier : Carrier)
    (unsigned : isUnsignedScalar carrier = true) :
    hashPolicy carrier = .primitiveUnsigned := by
  cases carrier <;> simp [isUnsignedScalar, hashPolicy] at unsigned ⊢

theorem primitive_array_renders_with_arrays_toString :
    renderPolicy .primitiveArray false = .primitiveArray := rfl

theorem object_array_renders_with_arrays_toString :
    renderPolicy .objectArray false = .objectArray := rfl

theorem unsigned_arrays_render_as_objects (carrier : Carrier)
    (array : carrier = .primitiveArray ∨ carrier = .objectArray) :
    renderPolicy carrier true = .appendObject := by
  cases array <;> subst carrier <;> rfl

theorem byte_and_short_render_widened_to_int (carrier : Carrier)
    (narrow : carrier = .byte ∨ carrier = .short) :
    renderPolicy carrier false = .appendInt := by
  cases narrow <;> subst carrier <;> rfl

theorem unsigned_scalars_render_as_objects (carrier : Carrier)
    (unsigned : isUnsignedScalar carrier = true) :
    renderPolicy carrier false = .appendObject := by
  cases carrier <;> simp [isUnsignedScalar, renderPolicy] at unsigned ⊢

end ParserProofs.JVMValueSemantics
