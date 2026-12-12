import ParserProofs.InlineAnalysis
import ParserProofs.Runtime.LeanBatch

/-
Record-shaped inline accessor scan for the generated word binding.
-/

namespace ParserProofs.Runtime.InlineAccessorScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  sibling : UInt8

structure Result where
  position : UInt64

-- @describe word ParserProofs.Runtime.InlineAccessorScan.run
def run (input : Input) : Result :=
  let tokens := input.tokens.toList.map UInt64.toNat
  ⟨UInt64.ofNat (iaScan tokens (input.sibling != 0))⟩

end ParserProofs.Runtime.InlineAccessorScan

/-
Record-shaped inline body scan for the generated word binding.
-/

namespace ParserProofs.Runtime.InlineBodyScan

open ParserProofs

structure Input where
  words : Array UInt64
  flags : UInt64

structure Result where
  consumed : UInt64

-- @describe word ParserProofs.Runtime.InlineBodyScan.run
def run (input : Input) : Result :=
  let flags := input.flags.toNat
  let params : IBSParams := {
    inBlock := flags % 2 == 1
    stopElse := (flags / 2) % 2 == 1
    stopCF := (flags / 4) % 2 == 1
    stopComma := (flags / 8) % 2 == 1
  }
  ⟨UInt64.ofNat (ibsScan params (input.words.toList.map UInt64.toNat))⟩

end ParserProofs.Runtime.InlineBodyScan

namespace ParserProofs.Runtime.InlineCalleeInstructionFactsFFI

open ParserProofs.InlineCalleeInstructionFacts

private def decodeEvent (kind first second : UInt64) : Option Event :=
  match kind.toNat with
  | 0 => if second == 0 then some (.mergeWrite first) else none
  | 1 => if first == 0 && second == 0 then some .returnUnit else none
  | 2 => if first == 0 && second == 0 then some .returnValue else none
  | 3 => if first == 0 && second == 0 then some .returnIfEqual else none
  | 4 => if first ≤ 2 then some (.nonLocalReturn first second) else none
  | _ => none

@[export kswiftk_lean_inline_callee_instruction_facts_compute]
def compute (context inputCount : USize) : IO Unit := do
  let wordCount := inputCount.toNat
  if wordCount < 2 then
    throw (IO.userError "Truncated inline callee instruction facts")
  let functionSymbol ← LeanBatch.read context 0
  let eventCount := (← LeanBatch.read context 1).toNat
  if eventCount > (wordCount - 2) / 3 || wordCount != 2 + eventCount * 3 then
    throw (IO.userError "Invalid inline callee instruction facts length")
  let mut events := Array.mkEmpty eventCount
  for index in [:eventCount] do
    let base := 2 + index * 3
    let kind ← LeanBatch.read context base.toUSize
    let first ← LeanBatch.read context (base + 1).toUSize
    let second ← LeanBatch.read context (base + 2).toUSize
    let some event := decodeEvent kind first second
      | throw (IO.userError "Invalid inline callee instruction fact")
    events := events.push event
  let state := scan functionSymbol events
  let mergeSlots := mergeSlotExprs state
  LeanBatch.append context (UInt64.ofNat state.inlineReturnCount)
  LeanBatch.append context (if state.hasValueReturn then 1 else 0)
  LeanBatch.append context (if state.hasReturnIfEqual then 1 else 0)
  LeanBatch.append context (if state.bodyOwnsNonLocalReturn then 1 else 0)
  LeanBatch.append context (UInt64.ofNat mergeSlots.size)
  for expr in mergeSlots do
    LeanBatch.append context expr

end ParserProofs.Runtime.InlineCalleeInstructionFactsFFI

/-
Record-shaped inline expansion budget state machine for the generated word
binding. Input is the flat encoding: opcode at 0, limits at 1-4, state at 5-6,
operation arguments at 7-12, ancestry count at 13, ancestry words from 14.
Output is the per-opcode result words; invalid inputs yield valid = 0.
-/

namespace ParserProofs.Runtime.InlineExpansionBudget

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

private def boolWord (value : Bool) : UInt64 :=
  if value then 1 else 0

-- @describe word ParserProofs.Runtime.InlineExpansionBudget.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 14 || natAt values 13 + 14 != values.size then ⟨0, #[]⟩ else
  let limits : ParserProofs.InlineExpansionBudget.Limits := {
    work := natAt values 1
    instructions := natAt values 2
    expressions := natAt values 3
    nesting := natAt values 4
  }
  let ancestry := ((values.toList.drop 14).map UInt64.toNat)
  let state : ParserProofs.InlineExpansionBudget.State := {
    work := natAt values 5
    nesting := natAt values 6
    ancestry := ancestry
    inlineSymbols := []
  }
  let expressionDelta := natAt values 7
  match natAt values 0 with
  | 0 =>
    let result := ParserProofs.InlineExpansionBudget.consumeWork limits state (natAt values 11) expressionDelta
    ⟨1, #[boolWord result.1, UInt64.ofNat result.2.work]⟩
  | 1 =>
    let result := ParserProofs.InlineExpansionBudget.enter limits state (natAt values 8) (natAt values 9) (inputAt values 10 != 0) expressionDelta
    ⟨1, #[boolWord result.accepted, UInt64.ofNat result.state.work, UInt64.ofNat result.state.nesting]⟩
  | 2 =>
    let result := ParserProofs.InlineExpansionBudget.leave state
    ⟨1, #[boolWord (natAt values 13 != 0), UInt64.ofNat result.nesting]⟩
  | 3 =>
    ⟨1, #[boolWord (ParserProofs.InlineExpansionBudget.permitsOutput limits (natAt values 11) expressionDelta)]⟩
  | 4 =>
    ⟨1, #[boolWord (ParserProofs.InlineExpansionBudget.permitsAdditional limits (natAt values 11) (natAt values 12) expressionDelta)]⟩
  | _ => ⟨0, #[]⟩

end ParserProofs.Runtime.InlineExpansionBudget

/-
Record-shaped mandatory inline-expansion decision for the generated scalar
binding. Flags must be boolean words; out-of-range flags report valid = 0.
-/

namespace ParserProofs.Runtime.InlineMandatoryExpansion

open ParserProofs.InlineMandatoryExpansion

structure Input where
  hasKnown : UInt64
  knownBodyless : UInt64
  declaredExists : UInt64
  declaredMatches : UInt64
  externalMatches : UInt64
  candidateCount : UInt64
  uniqueCandidateBodyless : UInt64

structure Result where
  valid : UInt64
  result : UInt64

-- @describe word ParserProofs.Runtime.InlineMandatoryExpansion.run
def run (input : Input) : Result :=
  if input.hasKnown > 1 || input.knownBodyless > 1 || input.declaredExists > 1
      || input.declaredMatches > 1 || input.externalMatches > 1
      || input.uniqueCandidateBodyless > 1 then ⟨0, 0⟩
  else
    let core : IMEInput := {
      hasKnown := input.hasKnown == 1
      knownBodyless := input.knownBodyless == 1
      declaredExists := input.declaredExists == 1
      declaredMatches := input.declaredMatches == 1
      externalMatches := input.externalMatches == 1
      candidateCount := input.candidateCount.toNat
      uniqueCandidateBodyless := input.uniqueCandidateBodyless == 1
    }
    ⟨1, if imeDecide core then 1 else 0⟩

end ParserProofs.Runtime.InlineMandatoryExpansion

namespace ParserProofs.Runtime.InlineMetadataDependenciesFFI

open ParserProofs.InlineMetadataDependencies (collectM)

@[extern "kswiftk_lean_inline_metadata_root"]
opaque readRoot (context index : USize) : UInt64

@[extern "kswiftk_lean_inline_metadata_load_row"]
opaque loadRow (context : USize) (node : UInt64) : IO USize

@[extern "kswiftk_lean_inline_metadata_read_edge"]
opaque readEdge (context index : USize) : IO UInt64

@[extern "kswiftk_lean_inline_metadata_emit_symbol"]
opaque emitSymbol (context : USize) (symbol : UInt32) : IO Unit

-- Dependency words store the Int32 bit pattern above a low-bit type tag.
@[export kswiftk_lean_inline_metadata_dependencies_compute]
def compute (context rootCount : USize) : IO Unit := do
  let roots := (Array.range rootCount.toNat).map fun index => readRoot context index.toUSize
  let required ← collectM roots fun node => do
    let count ← loadRow context node
    let mut row := Array.emptyWithCapacity count.toNat
    for index in [:count.toNat] do
      row := row.push (← readEdge context index.toUSize)
    return row
  for node in required do
    emitSymbol context (node >>> 1).toUInt32

end ParserProofs.Runtime.InlineMetadataDependenciesFFI

/-
Record-shaped inline recursive-callee detection for the generated scan
binding. Input is the adjacency encoding `[nodeCount, degree, targets...]...`;
the recursive positions are emitted in the trailing array. Malformed input
reports valid = 0.
-/

namespace ParserProofs.Runtime.InlineRecursiveCallees

open ParserProofs.InlineRecursiveCallees

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  positions : Array UInt64

private def decode (vals : Array UInt64) : Option IRCGraph :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  if inputCount < 1 then none
  else
    let nodeCount := wordAt 0
    if nodeCount == 0 then
      if inputCount == 1 then some #[] else none
    else if nodeCount >= inputCount then none
    else
      let rec go (cursor : Nat) (remaining : Nat) (acc : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
        match remaining with
        | 0 => some (acc, cursor)
        | n + 1 =>
          if cursor >= inputCount then none
          else
            let degree := wordAt cursor
            let cursor' := cursor + 1
            if degree > inputCount - cursor' then none
            else
              let targets := (List.range degree).map fun offset => wordAt (cursor' + offset)
              if targets.any (· >= nodeCount) then none
              else go (cursor' + degree) n (acc.push targets)
      termination_by remaining
      match go 1 nodeCount #[] with
      | none => none
      | some (graph, cursor) =>
        if cursor == inputCount then some graph else none

-- @describe word ParserProofs.Runtime.InlineRecursiveCallees.run
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some graph =>
    ⟨1, ((ircRecursiveCallees graph).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.InlineRecursiveCallees

namespace ParserProofs.InlineSnapshotScheduling

@[extern "kswiftk_lean_inline_snapshot_read_dependencies"]
opaque readDependencies (context : USize) (symbol : Symbol) : IO (Array Dependency)

@[export kswiftk_lean_inline_snapshot_schedule]
def scheduleSnapshots (context : USize) (roots : Array Symbol) : IO (Array Symbol) :=
  schedule roots (readDependencies context)

end ParserProofs.InlineSnapshotScheduling
