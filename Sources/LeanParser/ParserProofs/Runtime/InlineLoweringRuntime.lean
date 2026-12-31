import KIRProofs.InlineAndAliasLoweringPlans
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI

open ParserProofs.InlineCopyTargetTypeUpdate

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readBool (context : USize) (index : Nat) : Option Bool := do
  let word := (readInput context index.toUInt64).toNat
  guard (word ≤ 1)
  return word == 1

private def decisionWord : Decision → UInt64
  | .keep => 0
  | .setTargetType => 1
  | .rebindTarget => 2

@[export kswiftk_lean_inline_copy_target_type_update_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount.toNat != 6 then
    return failure
  let some isUnitPlaceholder := readBool context 0 | return failure
  let some sourceIsUnit := readBool context 1 | return failure
  let some sourceMatchesInlineReturn := readBool context 2 | return failure
  let some targetHasExpression := readBool context 3 | return failure
  let some targetHasType := readBool context 4 | return failure
  let some targetTypeMatchesSource := readBool context 5 | return failure
  let input : Input := {
    isUnitPlaceholder := isUnitPlaceholder
    sourceIsUnit := sourceIsUnit
    sourceMatchesInlineReturn := sourceMatchesInlineReturn
    targetHasExpression := targetHasExpression
    targetHasType := targetHasType
    targetTypeMatchesSource := targetTypeMatchesSource
  }
  writeOutput context 0 (decisionWord (decide input))
  return 1

structure Result where
  decision : UInt64

-- @describe word ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
def run (input : Input) : Result :=
  ⟨decisionWord (decide input)⟩

end ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI

/-
Record-shaped inline KIR expression alias resolution for the generated scan
binding. Input layout `[nodeCount, startIndex, successor...]`; the resolved
compact index is the fixed output with valid = 0 for malformed input.
-/

namespace ParserProofs.Runtime.InlineExprAliasResolution

open ParserProofs.InlineExprAliasResolution

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  resolved : UInt64

-- @describe word ParserProofs.Runtime.InlineExprAliasResolution.run
def run (input : Input) : Result :=
  let count := input.words.size
  if count < 2 then
    ⟨0, 0⟩
  else
    let nodeCount := (input.words.getD 0 0).toNat
    let start := (input.words.getD 1 0).toNat
    if nodeCount == 0 || start >= nodeCount || count != nodeCount + 2 then
      ⟨0, 0⟩
    else
      let steps := ((List.range nodeCount).map fun index =>
        (input.words.getD (index + 2) 0).toNat).toArray
      if steps.any fun target => target != nodeCount && nodeCount <= target then
        ⟨0, 0⟩
      else
        ⟨1, UInt64.ofNat (resolve steps start)⟩

end ParserProofs.Runtime.InlineExprAliasResolution

/-
Record-shaped inline label relocation for the generated scan binding. Input is
`[first, limit, sources...]`; the trailing array reproduces the original
`[nextLabel, (source, target)...]` encoding. A failed plan (label overflow)
reports valid = 0.
-/

namespace ParserProofs.Runtime.InlineLabelRelocation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

-- @describe word ParserProofs.Runtime.InlineLabelRelocation.run
def run (input : Input) : Result :=
  let wordAt := fun index => (input.words.getD index 0).toNat
  let first := wordAt 0
  let limit := wordAt 1
  let sources := ((input.words.toList.drop 2).map UInt64.toNat)
  match InlineLabelRelocation.plan sources first limit with
  | none => ⟨0, #[]⟩
  | some result =>
    let encoded : List UInt64 := UInt64.ofNat result.nextLabel ::
      (result.entries.flatMap fun (source, target) => [UInt64.ofNat source, UInt64.ofNat target])
    ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.InlineLabelRelocation

namespace ParserProofs.Runtime.InlineLambdaReturnSelection

structure SelectionInput where
  symbols : Array UInt64
  hasInvokedSymbol : Bool
  invokedSymbol : UInt64

structure SelectionResult where
  indexPlusOne : UInt64

-- @describe word ParserProofs.Runtime.InlineLambdaReturnSelection.run
def run (input : SelectionInput) : SelectionResult :=
  let invoked := if input.hasInvokedSymbol then some input.invokedSymbol else none
  match ParserProofs.InlineLambdaReturnSelection.select input.symbols invoked with
  | some index => ⟨UInt64.ofNat (index + 1)⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.InlineLambdaReturnSelection

namespace ParserProofs.Runtime.InlineParameterRebinding

open ParserProofs.InlineParameterRebinding

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  symbols : Array UInt64

/- Each row is [tag, destination, operand]. A copy's operand is its source expression.
   A symbol reference's operand is its symbol. Expression and symbol IDs carry Int32 bit patterns. -/
private def readEvents (words : Array UInt64) : Option (Array Event) := do
  let size := words.size
  if size % 3 != 0 then failure
  let mut events := Array.mkEmpty (size / 3)
  for offset in [:size:3] do
    let tag := words[offset]!
    let destination := words[offset + 1]!
    let operand := words[offset + 2]!
    let event ← match tag with
      | 0 => some Event.label
      | 1 => some (Event.copy destination operand)
      | 2 => some (Event.symbolRef destination operand)
      | 3 => some (Event.write destination)
      | _ => none
    events := events.push event
  return events

-- @describe word ParserProofs.Runtime.InlineParameterRebinding.run
def run (input : Input) : Result :=
  match readEvents input.words with
  | none => ⟨false, #[]⟩
  | some events => ⟨true, (scan events).toArray⟩

end ParserProofs.Runtime.InlineParameterRebinding

namespace ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI

open ParserProofs.InlinePrimitiveInvokeResults

@[extern "kswiftk_lean_word_plan_read_input"]
private opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
private opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def absent : UInt64 := 18446744073709551615

private def optional (word : UInt64) : Option UInt64 :=
  if word == absent then none else some word

/- Input rows are [opcode, result, operand, thrown, parameterReturn].
   Missing fields use UInt64.max. Output rows are [expression, type]. -/
private def decode (read : UInt64 → UInt64) (offset : UInt64) : Option Operation := do
  let result := read (offset + 1)
  let operand := read (offset + 2)
  let thrown := optional (read (offset + 3))
  let parameterReturn := optional (read (offset + 4))
  match (read offset).toNat with
  | 0 => return .constant (← optional result) parameterReturn
  | 1 => return .copy (← optional result) (← optional operand)
  | 2 => return .redefine (← optional result)
  | 3 => return .call (optional result) (optional operand) thrown parameterReturn
  | 4 => return .virtualCall (optional result) thrown
  | _ => none

@[inline] private def analyze (read : UInt64 → UInt64) (count : Nat) : Option State := do
  if count % 5 != 0 then none
  else
    let mut state : State := {}
    for row in [:count / 5] do
      let some operation := decode read (UInt64.ofNat (row * 5)) | return ← none
      state := step state operation
    return state

@[export kswiftk_lean_inline_primitive_invoke_results_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some state := analyze (readInput context) inputCount.toNat | return absent
  let mut written : UInt64 := 0
  for (expression, fact) in state do
    if let .invokeResult type := fact then
      writeOutput context written expression
      writeOutput context (written + 1) type
      written := written + 2
  return written

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  words : Array UInt64

-- @describe word ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI.run
def run (input : Input) : Result :=
  match analyze (fun index => input.words.getD index.toNat absent) input.words.size with
  | none => ⟨0, #[]⟩
  | some state => Id.run do
    let mut words := #[]
    for (expression, fact) in state do
      if let .invokeResult type := fact then
        words := (words.push expression).push type
    return ⟨1, words⟩

end ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI

/-
Record-shaped inline throw routing scan for the generated word binding.
Input: count, then per-instruction tag. Output: per-instruction action tag.
-/

namespace ParserProofs.Runtime.InlineThrowRoute

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  actions : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def instrOfUInt64 : UInt64 → ThrowInstr
  | 1 => .beginGuard
  | 2 => .endGuard
  | 3 => .callUnprotected
  | 4 => .virtualUnprotected
  | 5 => .rethrow
  | _ => .other

private def actionToUInt64 : RouteAction → UInt64
  | .pass => 0
  | .routeCall => 1
  | .routeRethrow => 2

-- @describe word ParserProofs.Runtime.InlineThrowRoute.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let instructions := (List.range count).map fun index => instrOfUInt64 (wordAt words (1 + index))
  let actions := routeScan instructions 0
  ⟨if valid then 1 else 0, (actions.map actionToUInt64).toArray⟩

end ParserProofs.Runtime.InlineThrowRoute

namespace ParserProofs.Runtime.InlineUnboxedArgumentFFI

open ParserProofs.InlineUnboxedArgument

@[extern "kswiftk_lean_inline_argument_read_definition"]
opaque readDefinitionWord (context : USize) (index : UInt64) (value : UInt32) : UInt64

@[extern "kswiftk_lean_inline_argument_read_callee"]
opaque readCallee (context : USize) (index : UInt64) : UInt32

-- The high 32 bits carry the definition tag, and the low 32 bits carry the source ID or callee ID.
private def readDefinition (context : USize) : ReadDefinition := fun index value =>
  let word := readDefinitionWord context index.toUInt64 value
  match word >>> 32 with
  | 1 => some (.copy word.toUInt32)
  | 2 => some (.call word.toUInt32)
  | _ => none

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute ParserProofs.Runtime.InlineUnboxedArgumentFFI.readCallee ParserProofs.Runtime.InlineUnboxedArgumentFFI.readDefinitionWord
@[export kswiftk_lean_inline_unboxed_argument_compute]
def compute (context : USize) (instructionCount : UInt64) (argument : UInt32)
    (calleeCount : UInt64) : IO UInt64 := do
  let mut callees := []
  for index in [:calleeCount.toNat] do
    callees := readCallee context index.toUInt64 :: callees
  return if alreadyUnboxed (readDefinition context) instructionCount.toNat callees argument then 1 else 0

end ParserProofs.Runtime.InlineUnboxedArgumentFFI
