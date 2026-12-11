import ParserProofs.TypeInference

set_option warningAsError true

/- Original module: ConstraintBoundInsert. -/

/-
Record-shaped constraint bound insertion for the generated scan binding.
Input is `[m, bound ids..., value id, relation bits...]`; the trailing array
reproduces the original `[count, result bound ids...]` encoding. Malformed
input reports valid = 0.
-/

namespace ParserProofs.Runtime.ConstraintBoundInsert

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

-- @describe word ParserProofs.Runtime.ConstraintBoundInsert.run
def run (input : Input) : Result :=
  let inputCount := input.words.size
  let inputAt := fun index => input.words.getD index 0
  if inputCount < 2 then ⟨0, #[]⟩
  else
    let m := (inputAt 0).toNat
    if inputCount != 2 + m + m * 2 then ⟨0, #[]⟩
    else
      let positions := List.range m
      let value := m
      let relBase := 2 + m
      let sub (a b : Nat) : Bool :=
        if a == value then
          if b < m then inputAt (relBase + b * 2) != 0 else false
        else if b == value then
          if a < m then inputAt (relBase + a * 2 + 1) != 0 else false
        else
          false
      let result := insertNonRedundant sub positions value
      ⟨1, (([UInt64.ofNat result.length] ++ result.map fun pos =>
        inputAt (1 + pos)) : List UInt64).toArray⟩

end ParserProofs.Runtime.ConstraintBoundInsert

/- Original module: ConstraintBoundPropagationFFI. -/

set_option warningAsError true

namespace ParserProofs.Runtime.ConstraintBoundPropagationFFI

open ParserProofs.ConstraintBoundPropagation

@[extern "kswiftk_lean_constraint_bounds_read"]
opaque readInput (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_constraint_bounds_is_subtype"]
opaque isSubtype (context : USize) (left right : UInt32) : Bool

@[extern "kswiftk_lean_constraint_bounds_emit"]
opaque emitBound (context : USize) (field : UInt8) (row : USize) (type : UInt32)
    (origin : UInt64) : IO Unit

def decodeOrigin (word : UInt64) : ParserProofs.ConstraintBoundPropagation.Origin :=
  match word.toNat with
  | 0 => .declared
  | id + 1 => .literal id

def encodeOrigin (origin : ParserProofs.ConstraintBoundPropagation.Origin) : UInt64 :=
  match origin with
  | .declared => 0
  | .literal id => UInt64.ofNat (id + 1)

@[export kswiftk_lean_constraint_bounds_compute]
def compute (context recordCount rowCount variableCount : USize) : IO Bool := do
  let mut lower : Array LowerBounds := Array.replicate rowCount.toNat {}
  let mut upper : Array (List TypeKey) := Array.replicate rowCount.toNat []
  let mut edges : List Edge := []
  for index in [:recordCount.toNat] do
    let offset := USize.ofNat index * 4
    let field := readInput context offset
    let row := (readInput context (offset + 1)).toNat
    let value := readInput context (offset + 2)
    if row >= rowCount.toNat then
      return false
    match field with
    | 0 =>
      lower := lower.modify row fun entry => { entry with types := value.toUInt32 :: entry.types }
    | 1 =>
      upper := upper.modify row (value.toUInt32 :: ·)
    | 2 =>
      let origin := decodeOrigin (readInput context (offset + 3))
      lower := lower.modify row fun entry =>
        { entry with marks := (value.toUInt32, origin) :: entry.marks }
    | 3 =>
      if value.toNat >= rowCount.toNat then
        return false
      edges := { left := row, right := value.toNat } :: edges
    | _ => return false

  let bounds := {
    lower := lower.map fun row => { row with types := row.types.reverse }
    upper := upper.map List.reverse
  }
  let result := propagate (isSubtype context) edges.reverse bounds variableCount.toNat
  for index in [:rowCount.toNat] do
    let row := result.lower[index]?.getD {}
    let rowIndex := USize.ofNat index
    for type in row.types do
      emitBound context 0 rowIndex type 0
    for type in result.upper[index]?.getD [] do
      emitBound context 1 rowIndex type 0
    for (type, origin) in row.marks do
      emitBound context 2 rowIndex type (encodeOrigin origin)
  return true

end ParserProofs.Runtime.ConstraintBoundPropagationFFI

/- Original module: ConstraintSolutionSelectionFFI. -/

set_option warningAsError true

namespace ParserProofs.Runtime.ConstraintSolutionSelectionFFI

open ParserProofs.ConstraintSolutionSelection

@[extern "kswiftk_lean_constraint_solution_read"]
opaque readInput (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_constraint_solution_lower"]
opaque lowerCandidate (context : USize) (row : USize) : TypeKey

@[extern "kswiftk_lean_constraint_solution_upper"]
opaque upperCandidate (context : USize) (row : USize) : TypeKey

@[extern "kswiftk_lean_constraint_solution_is_subtype"]
opaque isSubtype (context : USize) (lower upper : TypeKey) : Bool

@[extern "kswiftk_lean_constraint_solution_emit"]
opaque emitDecision (context : USize) (kind : UInt8) (row : USize)
    (candidate other : TypeKey) : IO Unit

private def decodeFlag (word : UInt64) : Option Bool :=
  if word == 0 then some false else if word == 1 then some true else none

private def readRow (context : USize) (row : Nat) : Option Row := Id.run do
  let offset := USize.ofNat row * 4
  let hasExplicit := decodeFlag (readInput context offset)
  let explicitType := (readInput context (offset + 1)).toUInt32
  let hasLower := decodeFlag (readInput context (offset + 2))
  let hasUpper := decodeFlag (readInput context (offset + 3))
  match hasExplicit, hasLower, hasUpper with
  | some hasExplicit, some hasLower, some hasUpper =>
    return some {
      explicit := if hasExplicit then some explicitType else none
      hasLower := hasLower
      hasUpper := hasUpper
    }
  | _, _, _ => return none

private def emitStep (context : USize) (step : Step) : IO Unit := do
  let row := USize.ofNat step.row
  match step.decision with
  | .selected candidate => emitDecision context 0 row candidate 0
  | .conflictingBounds lower upper => emitDecision context 1 row lower upper
  | .candidateError candidate => emitDecision context 2 row candidate 0

@[export kswiftk_lean_constraint_solution_compute]
def compute (context rowCount : USize) (errorType : TypeKey) : IO Bool := do
  let mut rows : Array Row := #[]
  for row in [:rowCount.toNat] do
    match readRow context row with
    | some value => rows := rows.push value
    | none => return false

  let steps := selectRows errorType rows.toList
    (fun row => lowerCandidate context (USize.ofNat row))
    (fun row => upperCandidate context (USize.ofNat row))
    (isSubtype context)
  for step in steps do
    emitStep context step
  return true

end ParserProofs.Runtime.ConstraintSolutionSelectionFFI

/- Original module: ConstructorInferenceDiagnosticFFI. -/

set_option warningAsError true

namespace ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI

open ParserProofs.ConstructorInferenceDiagnostic

@[extern "kswiftk_lean_constructor_inference_read"]
opaque read (context index : USize) (readEvidence : UInt8) : UInt8

@[export kswiftk_lean_constructor_inference_first_diagnostic]
def firstDiagnosticFrom (context count : USize) : UInt64 :=
  let facts := fun index =>
    let bits := read context (USize.ofNat index) 0
    ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0, bits &&& 8 != 0⟩
  let evidence := fun index =>
    let bits := read context (USize.ofNat index) 1
    ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0⟩
  match firstDiagnostic facts evidence 0 count.toNat with
  | none => 0
  | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI

/- Original module: CompoundContextualDiagnostic. -/

namespace ParserProofs.Runtime.CompoundContextualDiagnostic

open ParserProofs.CompoundContextualArgument

structure Input where
  retryEmittedError : UInt8
  recoveredIsError : UInt8
  recoveredContainsError : UInt8
  hasRemovedDiagnostics : UInt8

structure Result where
  restore : UInt8

-- @describe word ParserProofs.Runtime.CompoundContextualDiagnostic.run
def run (input : Input) : Result :=
  let restore := shouldRestoreDiagnostics
    (input.retryEmittedError != 0) (input.recoveredIsError != 0)
    (input.recoveredContainsError != 0) (input.hasRemovedDiagnostics != 0)
  ⟨if restore then 1 else 0⟩

end ParserProofs.Runtime.CompoundContextualDiagnostic

/- Original module: CompoundContextualGate. -/

namespace ParserProofs.Runtime.CompoundContextualGate

open ParserProofs.CompoundContextualArgument

structure Input where
  isInferableNestedCall : UInt8
  originalIsError : UInt8
  originalContainsNothing : UInt8
  hasCandidates : UInt8
  originalResolutionClean : UInt8

structure Result where
  eligible : UInt8
  shouldRetry : UInt8

-- @describe word ParserProofs.Runtime.CompoundContextualGate.run
def run (input : Input) : Result :=
  let eligible := contextualEligibility
    (input.isInferableNestedCall != 0) (input.originalIsError != 0) (input.originalContainsNothing != 0)
  let retry := shouldRetryNestedCall eligible (input.hasCandidates != 0) (input.originalResolutionClean != 0)
  ⟨if eligible then 1 else 0, if retry then 1 else 0⟩

end ParserProofs.Runtime.CompoundContextualGate

/- Original module: CompoundContextualPlan. -/

namespace ParserProofs.Runtime.CompoundContextualPlan

open ParserProofs.CompoundContextualArgument

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  hasUniqueExpected : UInt8
  expectedType : UInt64

private def noExpectedType : UInt64 := 0xffffffffffffffff

private def wordAt? (words : Array UInt64) (index : Nat) : Option UInt64 :=
  words[index]?

private def bit (flags n : UInt64) : Bool :=
  (flags / n) % 2 == 1

private def decodeProjectionKind : UInt64 → Option ProjectionKind
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .input
  | 3 => some .star
  | _ => none

private def decodeProjections :
    Nat → Nat → Array UInt64 → List ProjectionFact → Option (List ProjectionFact × Nat)
  | 0, cursor, _, acc => some (acc.reverse, cursor)
  | count + 1, cursor, words, acc => do
      let originalWord ← wordAt? words cursor
      let expectedWord ← wordAt? words (cursor + 1)
      let containsNothingWord ← wordAt? words (cursor + 2)
      let equalWord ← wordAt? words (cursor + 3)
      let original ← decodeProjectionKind originalWord
      let expected ← decodeProjectionKind expectedWord
      decodeProjections count (cursor + 4) words
        (⟨original, expected, containsNothingWord != 0, equalWord != 0⟩ :: acc)

private def decodeCandidates :
    Nat → Nat → Array UInt64 → List CandidateFact → Option (List CandidateFact × Nat)
  | 0, cursor, _, acc => some (acc.reverse, cursor)
  | count + 1, cursor, words, acc => do
      let flags ← wordAt? words cursor
      let expectedType ← wordAt? words (cursor + 1)
      let projectionCount ← wordAt? words (cursor + 2)
      if expectedType >= 0x100000000 then
        none
      else
        let projectionStart := cursor + 3
        let (projections, nextCursor) ← decodeProjections projectionCount.toNat projectionStart words []
        decodeCandidates count nextCursor words
          (⟨bit flags 1, bit flags 2, bit flags 4, bit flags 8, bit flags 16,
             expectedType.toNat, projections⟩ :: acc)

private def decode (words : Array UInt64) : Option (Bool × List CandidateFact) := do
  let flags ← wordAt? words 0
  let candidateCount ← wordAt? words 1
  let (candidates, cursor) ← decodeCandidates candidateCount.toNat 2 words []
  if cursor == words.size then
    some (bit flags 1, candidates)
  else
    none

-- @describe word ParserProofs.Runtime.CompoundContextualPlan.run
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, noExpectedType⟩
  | some (originalIsError, candidates) =>
      match uniqueExpectedType originalIsError candidates with
      | some type => ⟨1, 1, type.toUInt64⟩
      | none => ⟨1, 0, noExpectedType⟩

end ParserProofs.Runtime.CompoundContextualPlan

/- Original module: DestinationHOFBound. -/

namespace ParserProofs.Runtime.DestinationHOFBound

open ParserProofs.DestinationHOFBound

structure Input where
  callee : UInt8
  isMapReceiver : Bool
  argumentCount : UInt64
  projection0 : UInt8
  projection1 : UInt8

structure Result where
  bound : UInt8
  arity : UInt64
  argument0 : UInt8
  argument1 : UInt8
  valid : Bool

def calleeFromCode : Nat → Option Callee
  | 0 => some .filterTo
  | 1 => some .filterNotTo
  | 2 => some .mapTo
  | 3 => some .flatMapTo
  | 4 => some .mapNotNullTo
  | 5 => some .mapIndexedTo
  | 6 => some .mapIndexedNotNullTo
  | 7 => some .flatMapIndexedTo
  | 8 => some .associateTo
  | 9 => some .filterIndexedTo
  | 10 => some .mapKeysTo
  | 11 => some .mapValuesTo
  | _ => none

def projectionFromCode : Nat → Option Projection
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .«in»
  | 3 => some .star
  | 4 => some .missing
  | _ => none

def boundCode : Bound → UInt8
  | .mutableCollection => 0
  | .mutableMap => 1

def argumentCode : ArgumentPlan → UInt8
  | .useProjection => 0
  | .nothing => 1
  | .unused => 2

-- @describe word ParserProofs.Runtime.DestinationHOFBound.run
def run (input : Input) : Result :=
  match calleeFromCode input.callee.toNat,
        projectionFromCode input.projection0.toNat,
        projectionFromCode input.projection1.toNat with
  | some callee, some first, some second =>
    let planned := ParserProofs.DestinationHOFBound.plan
      callee input.isMapReceiver input.argumentCount.toNat first second
    ⟨boundCode planned.bound, UInt64.ofNat planned.arity,
      argumentCode planned.argument0, argumentCode planned.argument1, true⟩
  | _, _, _ => ⟨0, 0, 0, 0, false⟩

end ParserProofs.Runtime.DestinationHOFBound

/- Original module: GlbDecision. -/

/-
Record-shaped GlbDecision decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.GlbDecision

structure DecisionInput where
  isEmpty : UInt8
  allEqual : UInt8
  containsNothing : UInt8
  containsNullableNothing : UInt8
  nullableNothingSubsumesAll : UInt8

structure DecisionResult where
  tag : UInt8

private def isValid (tag : UInt8) : Bool := tag != 0

-- @describe scalar ParserProofs.Runtime.GlbDecision.run
def run (input : DecisionInput) : DecisionResult :=
  match ParserProofs.glbSelect (isValid input.isEmpty) (isValid input.allEqual) (isValid input.containsNothing) (isValid input.containsNullableNothing) (isValid input.nullableNothingSubsumesAll) with
  | .errorType => ⟨0⟩
  | .singleType => ⟨1⟩
  | .nullableNothing => ⟨2⟩
  | .nothing => ⟨3⟩
  | .intersection => ⟨4⟩

end ParserProofs.Runtime.GlbDecision

/- Original module: IncrementDecrementInference. -/

namespace ParserProofs.Runtime.IncrementDecrementInference

open ParserProofs.IncrementDecrementInference

structure InferenceInput where
  receiver : UInt8
  operatorStatus : UInt8
  isMutable : UInt8
  returnsValue : UInt8

structure InferenceResult where
  action : UInt8

private def decodeReceiver : UInt8 → Receiver
  | 0 => .builtinNumeric
  | 1 => .otherPrimitive
  | 2 => .errorType
  | _ => .other

private def decodeOperatorStatus : UInt8 → OperatorStatus
  | 0 => .pending
  | 1 => .missing
  | 2 => .diagnosed
  | 3 => .incompatibleResult
  | 4 => .compatibleErrorResult
  | _ => .compatibleResult

private def encodeAction : Action → UInt8
  | .continueCompoundAssignment => 0
  | .resolveOperator => 1
  | .applyBuiltinValue => 2
  | .applyOperatorValue => 3
  | .applyOperatorUnit => 4
  | .rejectImmutable => 5
  | .rejectMissingOperator => 6
  | .rejectOperatorResult => 7
  | .emitOperatorDiagnostic => 8

-- @describe scalar ParserProofs.Runtime.IncrementDecrementInference.run
def run (input : InferenceInput) : InferenceResult :=
  { action := encodeAction (decide (decodeReceiver input.receiver)
      (decodeOperatorStatus input.operatorStatus) (input.isMutable != 0) (input.returnsValue != 0)) }

end ParserProofs.Runtime.IncrementDecrementInference

/- Original module: InferredFunctionReturnProbe. -/

namespace ParserProofs.Runtime.InferredFunctionReturnProbe

open ParserProofs.InferredFunctionReturns

structure Input where
  hasError : UInt8
  hasRecursiveError : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.InferredFunctionReturnProbe.run
def run (input : Input) : Result :=
  match chooseProbe {
    hasError := input.hasError != 0
    hasRecursiveError := input.hasRecursiveError != 0
  } with
  | .keep => ⟨0⟩
  | .rollback => ⟨1⟩

end ParserProofs.Runtime.InferredFunctionReturnProbe

/- Original module: InferredFunctionReturnRecursion. -/

namespace ParserProofs.Runtime.InferredFunctionReturnRecursion

open ParserProofs.InferredFunctionReturns

structure Input where
  isRegistered : UInt8
  isChecking : UInt8
  hasDuplicateDiagnostic : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.InferredFunctionReturnRecursion.run
def run (input : Input) : Result :=
  match chooseRecursion {
    isRegistered := input.isRegistered != 0
    isChecking := input.isChecking != 0
    hasDuplicateDiagnostic := input.hasDuplicateDiagnostic != 0
  } with
  | .inactive => ⟨0⟩
  | .deferOnly => ⟨1⟩
  | .deferAndDiagnose => ⟨2⟩

end ParserProofs.Runtime.InferredFunctionReturnRecursion

/- Original module: InferredFunctionReturnStart. -/

namespace ParserProofs.Runtime.InferredFunctionReturnStart

open ParserProofs.InferredFunctionReturns

structure Input where
  isRegistered : UInt8
  isChecked : UInt8
  isChecking : UInt8
  isDeferred : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.InferredFunctionReturnStart.run
def run (input : Input) : Result :=
  match chooseStart {
    isRegistered := input.isRegistered != 0
    isChecked := input.isChecked != 0
    isChecking := input.isChecking != 0
    isDeferred := input.isDeferred != 0
  } with
  | .skip => ⟨0⟩
  | .eager => ⟨1⟩

end ParserProofs.Runtime.InferredFunctionReturnStart

/- Original module: NestedCallExpectedTypeFFI. -/

set_option warningAsError true

namespace ParserProofs.Runtime.NestedCallExpectedTypeFFI

open ParserProofs.NestedCallExpectedType

@[extern "kswiftk_lean_nested_call_expected_shape"]
opaque readShape (context : USize) (type : UInt32) : IO UInt64

@[extern "kswiftk_lean_nested_call_expected_argument"]
opaque readArgument (context : USize) (type : UInt32) (index : USize) : IO UInt64

@[extern "kswiftk_lean_nested_call_expected_is_linked_hash_map"]
opaque isLinkedHashMap (context : USize) : IO Bool

@[extern "kswiftk_lean_nested_call_expected_emit_invariant_argument"]
opaque emitInvariantArgument (context : USize) (type : UInt32) : IO Unit

-- The high word is a shape or projection tag. Nominal shape tags encode arity + 3.
-- The low word carries the nominal symbol or the projected type ID.
private def typeView (context : USize) : TypeView IO where
  shape type := do
    let word ← readShape context type
    return match (word >>> 32).toNat with
      | 0 => .other
      | 1 => .any
      | 2 => .nullableAny
      | arity + 3 => .nominal word.toUInt32 arity
  argument type index := do
    let word ← readArgument context type (USize.ofNat index)
    return match word >>> 32 with
      | 0 => .star
      | 1 => .invariant word.toUInt32
      | 2 => .covariant word.toUInt32
      | _ => .contravariant word.toUInt32

-- Refinement returns 0 or 1. A concrete plan returns 0 for no candidate,
-- 1 for the original nominal type, or 2 for the LinkedHashMap constructor.
@[export kswiftk_lean_nested_call_expected_compute]
def compute (context : USize) (mode : UInt8) (original expected : UInt32) : IO UInt64 := do
  let view := typeView context
  match mode with
  | 0 => return if ← refinesAnyArgument view original expected then 1 else 0
  | 1 =>
    let some plan ← concretePlan view original expected (isLinkedHashMap context) | return 0
    for type in plan.invariantArguments do
      emitInvariantArgument context type
    return match plan.source with
      | .original => 1
      | .linkedHashMap => 2
  | _ => throw (IO.userError "Unknown nested call expected type operation")

end ParserProofs.Runtime.NestedCallExpectedTypeFFI

/- Original module: TypeVariableSearchFFI. -/

namespace ParserProofs.Runtime.TypeVariableSearchFFI

@[extern "kswiftk_lean_type_variable_load_node"]
opaque loadNode (context : USize) (node : UInt32) : IO UInt64

@[extern "kswiftk_lean_type_variable_read_child"]
opaque readChild (context : USize) (index : USize) : IO UInt32

private def load (context : USize) (node : Nat) : IO TypeVariableSearch.Node := do
  -- The low bits indicate mapped and captured parameters. The rest is the child count.
  let header ← loadNode context (UInt32.ofNat node)
  let mut children := []
  for index in [:(header >>> 2).toNat] do
    let child ← readChild context (USize.ofNat index)
    children := child.toNat :: children
  return ⟨header &&& 1 != 0, header &&& 2 != 0, children.reverse⟩

@[export kswiftk_lean_type_variable_search]
def search (context : USize) (root : UInt32) : IO Bool :=
  TypeVariableSearch.containsWith (load context) root

end ParserProofs.Runtime.TypeVariableSearchFFI
