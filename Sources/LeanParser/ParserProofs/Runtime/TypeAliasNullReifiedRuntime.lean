import ParserProofs.TypeAliasNullReified
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.Runtime.ActualTypeAlias

open ParserProofs.ActualTypeAlias

@[extern "kswiftk_lean_actual_typealias_lookup"]
opaque readFact (context : USize) (field : UInt8) (id : UInt32) : IO UInt64

-- UINT64_MAX marks absent facts. Class type facts store their symbol in the low 32 bits
-- and non-nullability in bit 32. Symbol facts store the kind and the expect bit at bit 8.
private def lookup (context : USize) : Lookup IO where
  underlyingClass id := do
    let fact ← readFact context 0 id
    return if fact == UInt64.ofNat (2 ^ 64 - 1) then none else some (fact.toUInt32, fact >>> 32 != 0)
  symbol id := do
    let fact ← readFact context 1 id
    return if fact == UInt64.ofNat (2 ^ 64 - 1) then none else some ⟨fact.toUInt8, fact >>> 8 != 0⟩
  actual id := do
    let fact ← readFact context 2 id
    return if fact >>> 32 == 0 then some fact.toUInt32 else none
  parent id := do
    let fact ← readFact context 3 id
    return if fact >>> 32 == 0 then some fact.toUInt32 else none

-- @describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.target ParserProofs.Runtime.ActualTypeAlias.readFact
@[export kswiftk_lean_actual_typealias_target]
def target (context : USize) (start : UInt32) (resolveMemberOwner : UInt8) : IO UInt64 := do
  let result ← if resolveMemberOwner == 0 then targetClass (lookup context) start else memberOwner (lookup context) start
  return (result.map UInt32.toUInt64).getD (UInt64.ofNat (2 ^ 32))

-- @describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.member ParserProofs.Runtime.ActualTypeAlias.readFact
@[export kswiftk_lean_actual_typealias_member]
def member (context : USize) (owner : UInt32) (expectedKind : UInt8) (candidate : UInt32)
    (kind : UInt8) : IO UInt64 := do
  return if ← memberMatches (lookup context) owner expectedKind candidate kind then 1 else 0

end ParserProofs.Runtime.ActualTypeAlias

namespace ParserProofs.Runtime.TypeAliasConstructorPlanFFI

open ParserProofs.TypeAliasConstructorPlan

private def noTarget : UInt64 := 0xffffffffffffffff

private def decodeArgument (word : UInt64) : OwnerArgument :=
  if word == noTarget then .star
  else if word == noTarget - 1 then .concrete
  else .parameter word.toUInt32

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  constructorCount : UInt64
  words : Array UInt64

-- The model's constructor indices are an arithmetic range. Materialize it only
-- in the caller, rather than allocating from an untrusted count in the bridge.
private theorem specializeCompactEq (classCount parameterCount : Nat)
    (aliasSymbols : Array UInt32) (ownerArguments : Array OwnerArgument) (reified : Array Nat)
    (fits : classCount ≤ parameterCount) :
    specialize classCount parameterCount aliasSymbols ownerArguments reified =
      (specialize classCount classCount aliasSymbols ownerArguments reified).map
        (fun plan => { plan with constructorIndices := Array.range' classCount (parameterCount - classCount) }) := by
  simp [specialize, Nat.not_lt.mpr fits]
  split <;> simp_all

-- @describe word ParserProofs.Runtime.TypeAliasConstructorPlanFFI.run
def run (input : Input) : Result := Id.run do
  let w := input.words
  let invalid : Result := ⟨false, 0, #[]⟩
  if w.size < 4 then return invalid
  let classCount := w[0]!.toNat
  let parameterCount := w[1]!.toNat
  let ownerCount := w[2]!.toNat
  let aliasCount := w[3]!.toNat
  let reifiedStart := 4 + ownerCount + aliasCount
  if reifiedStart > w.size || classCount > parameterCount then return invalid
  let ownerArguments := (w.extract 4 (4 + ownerCount)).map decodeArgument
  let aliasSymbols := (w.extract (4 + ownerCount) reifiedStart).map UInt64.toUInt32
  let reified := (w.extract reifiedStart w.size).map UInt64.toNat
  let some plan := specialize classCount classCount aliasSymbols ownerArguments reified
    | return invalid
  let words := plan.aliasBoundTargets.map (fun target => (target.map Nat.toUInt64).getD noTarget) ++
      plan.reifiedIndices.map Nat.toUInt64
  return ⟨true, (parameterCount - classCount).toUInt64, words⟩

end ParserProofs.Runtime.TypeAliasConstructorPlanFFI

namespace ParserProofs.Runtime.TypeAnnotationParameterScopeFFI

open ParserProofs.TypeAnnotationParameterScope

@[extern "kswiftk_lean_type_annotation_scope_query"]
opaque query (context : USize) (operation : UInt8) (index : UInt64) : IO UInt64

@[extern "kswiftk_lean_type_annotation_scope_emit"]
opaque emit (context : USize) (name symbol : UInt32) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def readOwner (context : USize) (symbol : UInt32) : IO Owner := do
  let flags ← query context 0 symbol.toUInt64
  let kindCode := (flags &&& 3).toNat
  let kind := if kindCode == ParserProofs.GeneratedEnumCodes.typeAnnotationScopeOwnerNominal then .nominal
    else if kindCode == ParserProofs.GeneratedEnumCodes.typeAnnotationScopeOwnerTypeAlias then .typeAlias
    else .other
  return ⟨kind, flags &&& 4 != 0, flags &&& 8 != 0⟩

private def readParameters (context : USize) (symbol : UInt32) (source : ParameterSource)
    (bindings : Bindings) : IO Bindings := do
  let operation := match source with
    | .nominal => 2
    | .typeAlias => 3
    | .signature => 4
  let count ← query context operation symbol.toUInt64
  let mut result := bindings
  for index in [:count.toNat] do
    let entry ← query context 5 index.toUInt64
    if entry != missing then
      result := bind result (entry >>> 32).toUInt32 entry.toUInt32
  return result

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.compute ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.query ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.emit
@[export kswiftk_lean_type_annotation_scope_compute]
def compute (context : USize) (first : UInt32) : IO UInt64 := do
  let metadata : Metadata IO := {
    owner := readOwner context
    parent := fun symbol => do
      let parent ← query context 1 symbol.toUInt64
      return if parent == missing then none else some parent.toUInt32
    parameters := readParameters context
  }
  let some bindings ← collect metadata first | return missing
  for (name, symbol) in bindings.toList do
    emit context name symbol
  return 0

end ParserProofs.Runtime.TypeAnnotationParameterScopeFFI

namespace ParserProofs.Runtime.ClassRefReceiverNullabilityFFI

open ParserProofs.ClassRefReceiverNullability

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def decode (read : Nat → Nat) (wordCount : Nat) : Option (Bool × Bool × Array Node) := do
  guard (wordCount ≥ 3)
  let stable := read 0
  let flowNonNull := read 1
  let nodeCount := read 2
  guard (stable ≤ 1 && flowNonNull ≤ 1 && nodeCount > 0 && nodeCount ≤ (wordCount - 3) / 3)
  let mut nodes := Array.mkEmpty nodeCount
  let mut cursor := 3
  for _ in [:nodeCount] do
    guard (cursor + 3 ≤ wordCount)
    let kind := read cursor
    let nullable := read (cursor + 1)
    let dependencyCount := read (cursor + 2)
    cursor := cursor + 3
    guard (nullable ≤ 1 && dependencyCount ≤ wordCount - cursor)
    let mut edges := []
    for _ in [:dependencyCount] do
      let edge := read cursor
      guard (edge < nodeCount)
      edges := edge :: edges
      cursor := cursor + 1
    let node ← match kind with
      | 0 => do
        guard (edges.isEmpty)
        pure (.leaf (nullable == 1))
      | 1 => pure (.parameter (nullable == 1) edges.reverse)
      | 2 => do
        guard (nullable == 0)
        pure (.intersection edges.reverse)
      | _ => none
    nodes := nodes.push node
  guard (cursor == wordCount)
  return (stable == 1, flowNonNull == 1, nodes)

-- Input: [stable, flowNonNull, nodeCount, ...nodes], with the root at index 0.
-- Each node is [kind, nullable, dependencyCount, ...dependencyIndices].
private def resolve (read : Nat → Nat) (wordCount : Nat) : Option Bool := do
  let (stable, flowNonNull, nodes) ← decode read wordCount
  return canBeNull nodes stable flowNonNull

-- Retained for the generated compatibility export for the original C ABI.
@[export kswiftk_lean_class_ref_receiver_nullability_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some result :=
      resolve (fun index => (readInput context index.toUInt64).toNat) inputCount.toNat
    | return 18446744073709551615
  writeOutput context 0 (if result then 1 else 0)
  return 1

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  nullable : Bool

-- @describe word ParserProofs.Runtime.ClassRefReceiverNullabilityFFI.run
def run (input : Input) : Result :=
  match resolve (fun index => (input.words[index]?.getD 18446744073709551615).toNat) input.words.size with
  | none => ⟨false, false⟩
  | some nullable => ⟨true, nullable⟩

end ParserProofs.Runtime.ClassRefReceiverNullabilityFFI

/- Typed word-ABI bridge for one implicit-receiver compatibility step. -/

namespace ParserProofs.Runtime.ImplicitReceiverNullabilityCompatibility

open ParserProofs.ImplicitReceiverNullability

structure Input where
  stage : UInt8
  callSiteNullability : UInt8
  subtypeMatch : Bool
  declaredIsTypeParam : Bool
  boundsExhausted : Bool
  boundNullability : UInt8

structure Result where
  action : UInt8

def decodeNullability : UInt8 → ParserProofs.Nullability
  | tag =>
    if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNonNull then .nonNull
    else if tag.toNat == ParserProofs.GeneratedEnumCodes.nullabilityNullable then .nullable
    else .platformType

def decodeStage : UInt8 → CompatStage
  | 1 => .subtype
  | 2 => .typeParamShape
  | 3 => .bounds
  | _ => .initial

def encodeAction : CompatAction → UInt8
  | .compatible => 0
  | .incompatible => 1
  | .needSubtype => 2
  | .needTypeParamShape => 3
  | .needBoundNullability => 4

-- @describe scalar ParserProofs.Runtime.ImplicitReceiverNullabilityCompatibility.run
def run (input : Input) : Result :=
  let facts : CompatFacts := {
    callSiteNullability := decodeNullability input.callSiteNullability
    subtypeMatch := input.subtypeMatch
    declaredIsTypeParam := input.declaredIsTypeParam
    boundsExhausted := input.boundsExhausted
    boundNullability := decodeNullability input.boundNullability
  }
  ⟨encodeAction (compatActionAtStage (decodeStage input.stage) facts)⟩

end ParserProofs.Runtime.ImplicitReceiverNullabilityCompatibility

/-
Record-shaped null assertion decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.NullAssertPlan

structure NullAssertScalarInput where
  probeCannotBeNull : Bool
  hasMessage : Bool
  hasPrimitiveUnbox : Bool
  hasValueClassUnbox : Bool

structure NullAssertScalarResult where
  probeRoute : ParserProofs.ProbeRoute
  resultRoute : ParserProofs.NullAssertResultRoute

-- @describe scalar ParserProofs.Runtime.NullAssertPlan.run
def run (input : NullAssertScalarInput) : NullAssertScalarResult :=
  let semantic : ParserProofs.NullAssertInput := {
    probeCannotBeNull := input.probeCannotBeNull
    hasMessage := input.hasMessage
    hasPrimitiveUnbox := input.hasPrimitiveUnbox
    hasValueClassUnbox := input.hasValueClassUnbox
  }
  { probeRoute := ParserProofs.probeRoute semantic, resultRoute := ParserProofs.resultRoute semantic }

end ParserProofs.Runtime.NullAssertPlan

namespace ParserProofs.Runtime.CatchTypeResolutionFFI

open CatchTypeResolution

@[extern "kswiftk_lean_catch_type_lookup"]
opaque query (context : USize) (operation : UInt8) (index : USize) : IO UInt8

-- @describe borrowedQueryScan ParserProofs.Runtime.CatchTypeResolutionFFI.compute ParserProofs.Runtime.CatchTypeResolutionFFI.query
@[export kswiftk_lean_catch_type_resolution_compute]
def compute (context pathLength : USize) (hasType typeResolved : UInt8) : IO UInt64 := do
  let lookup : Lookup → IO Bool := fun step => do
    let matched ← match step with
      | .exact => query context 0 0
      | .scopeRoot => query context 1 0
      | .member index => query context 2 index.toUSize
    return matched != 0
  match ← resolve lookup (hasType != 0) (typeResolved != 0) pathLength.toNat with
  | .missingType => return 0
  | .unresolved => return 1
  | .resolved => return 2

end ParserProofs.Runtime.CatchTypeResolutionFFI

namespace ParserProofs.Runtime.ReifiedCallTokenPlan

open ParserProofs.ReifiedCallTokenPlan

structure ScanInput where
  facts : Array UInt64
  runtimeBridge : Bool

structure ScanResult where
  words : Array UInt64

def decodeShape (raw : UInt64) : SourceShape :=
  match raw.toNat with
  | 1 => .typeParameter
  | 2 => .anyIntersection
  | _ => .concrete

def tokenCode : TokenAction → UInt64
  | .encodeArgument => 0
  | .forwardParameter => 1
  | .forwardNullableParameter => 2
  | .encodeAny => 3

def componentCode : ComponentAction → UInt64
  | .omit => 0
  | .argument => 1
  | .typeParameter => 2
  | .any => 3

-- @describe word ParserProofs.Runtime.ReifiedCallTokenPlan.run
def run (input : ScanInput) : ScanResult := Id.run do
  if input.facts.size % 3 != 0 then return ⟨#[]⟩
  let arguments := (List.range (input.facts.size / 3)).map fun index =>
    let offset := index * 3
    {
      shape := decodeShape input.facts[offset]!
      parameterReified := input.facts[offset + 1]! == 1
      parameterNullable := input.facts[offset + 2]! == 1
    }
  let plans := plan input.runtimeBridge arguments.toArray
  let words := plans.foldl (init := #[]) fun result argument =>
    (result.push (tokenCode argument.token)).push (componentCode argument.component)
  return ⟨words⟩

end ParserProofs.Runtime.ReifiedCallTokenPlan

/-
Record-shaped reified enumValues lowering scan for the generated typed binding.
-/

namespace ParserProofs.Runtime.ReifiedEnumValuesLowering

open ParserProofs.ReifiedEnumValuesLowering

structure ScanInput where
  words : Array UInt64
  isInline : Bool

structure ScanResult where
  valid : Bool
  diagnostics : UInt64
  rows : Array UInt64

private def rowWidth : Nat := 12

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolAt (words : Array UInt64) (index : Nat) : Bool :=
  wordAt words index != 0

private def decodeCallee (raw : UInt64) : CalleeKind :=
  match raw with
  | 1 => .captureLoad
  | 2 => .pairFirst
  | _ => .other

private def decodeRow (words : Array UInt64) (offset : Nat) : InstructionFacts :=
  match wordAt words offset with
  | 1 =>
      .constInt (wordAt words (offset + 1)) (wordAt words (offset + 2))
  | 2 =>
      .constSymbol (wordAt words (offset + 1)) (boolAt words (offset + 11))
  | 3 =>
      .copy (wordAt words (offset + 1)) (wordAt words (offset + 2))
  | 4 =>
      .call {
        argument := wordAt words (offset + 1)
        result := wordAt words (offset + 2)
        callee := decodeCallee (wordAt words (offset + 3))
        argumentCount := (wordAt words (offset + 4)).toNat
        argumentPresent := boolAt words (offset + 5)
        resultPresent := boolAt words (offset + 6)
        symbolPresent := boolAt words (offset + 7)
        enumValuesIntrinsic := boolAt words (offset + 8)
        directLiteralPresent := boolAt words (offset + 9)
        directLiteralValue := wordAt words (offset + 10)
      }
  | _ => .other

private def decodeRows (words : Array UInt64) (count : Nat) : List InstructionFacts :=
  (List.range count).map fun index => decodeRow words (1 + index * rowWidth)

private def decodeTokens (words : Array UInt64) (start count : Nat) : List UInt64 :=
  (List.range count).map fun index => wordAt words (start + index)

private def actionCode : LoweringAction → UInt64
  | .passThrough => 0
  | .concreteEnum => 1
  | .runtimeToken => 2
  | .keepWithDiagnostic => 3
  | .keepWithoutDiagnostic => 4

private def encodeRows (rows : List ActionRow) : Array UInt64 :=
  rows.foldl (init := #[]) fun encoded row =>
    let withPresence := (encoded.push (actionCode row.action)).push
      (if row.token.isSome then 1 else 0)
    withPresence.push (row.token.getD 0)

/--
Input layout: `[instructionCount] + fixed twelve-word instruction rows +
[concreteTokenCount] + concrete token bit patterns`. Malformed input is
rejected explicitly so a truncated bridge buffer cannot become a partial
lowering plan.
-/
-- @describe word ParserProofs.Runtime.ReifiedEnumValuesLowering.run
def run (input : ScanInput) : ScanResult :=
  if input.words.size < 1 then
    ⟨false, 0, #[]⟩
  else
    let instructionCount := (wordAt input.words 0).toNat
    let tokenCountIndex := 1 + instructionCount * rowWidth
    if input.words.size < tokenCountIndex + 1 then
      ⟨false, 0, #[]⟩
    else
      let concreteCount := (wordAt input.words tokenCountIndex).toNat
      if input.words.size != tokenCountIndex + 1 + concreteCount then
        ⟨false, 0, #[]⟩
      else
        let instructions := decodeRows input.words instructionCount
        let concreteTokens := decodeTokens input.words (tokenCountIndex + 1) concreteCount
        let rows := scan instructions concreteTokens input.isInline
        ⟨true, UInt64.ofNat (diagnosticCount rows), encodeRows rows⟩

end ParserProofs.Runtime.ReifiedEnumValuesLowering

/-
Record-shaped reified patch decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ReifiedPatchPlan

open ParserProofs.ReifiedPatchPlan

structure DecisionInput where
  operation : UInt8
  placeholderOpcode : UInt8
  dimensions : UInt8
  hasTypeArgument : Bool
  typeNullable : Bool
  markerNullable : Bool
  classCheckSupported : Bool
  stackMapHasNull : Bool

structure DecisionResult where
  action : PatchAction

-- @describe scalar ParserProofs.Runtime.ReifiedPatchPlan.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨decide ⟨input.operation, input.placeholderOpcode, input.dimensions,
    input.hasTypeArgument, input.typeNullable, input.markerNullable,
    input.classCheckSupported, input.stackMapHasNull⟩⟩

end ParserProofs.Runtime.ReifiedPatchPlan
