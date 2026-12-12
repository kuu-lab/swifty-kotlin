import ParserProofs.CoroutineGC
import Init.Data.BitVec.Lemmas

set_option warningAsError true

section

set_option warningAsError true

namespace ParserProofs.Runtime.CoroutineLivenessFFI

@[extern "kswiftk_lean_liveness_successor_count"]
opaque successorCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_successor_at"]
opaque successorAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_use_count"]
opaque useCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_use_at"]
opaque useAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_def_count"]
opaque defCount (context instruction : USize) : USize

@[extern "kswiftk_lean_liveness_def_at"]
opaque defAt (context instruction ordinal : USize) : USize

@[extern "kswiftk_lean_liveness_write_word"]
opaque writeWord (context instruction wordIndex : USize) (word : UInt64) (isOut : USize) : IO Unit

def readRow (context instruction : USize)
    (count : USize → USize → USize)
    (read : USize → USize → USize → USize) : Array Nat :=
  (Array.range (count context instruction).toNat).map fun ordinal =>
    (read context instruction ordinal.toUSize).toNat

def readMask (context instruction variableCount : USize)
    (count : USize → USize → USize)
    (read : USize → USize → USize → USize) : Array Bool :=
  let size := variableCount.toNat
  (Array.range (count context instruction).toNat).foldl (fun mask ordinal =>
    let value := (read context instruction ordinal.toUSize).toNat
    if value < size then mask.setIfInBounds value true else mask
  ) (Array.replicate size false)

def readProgram (context instructionCount variableCount : USize) : ParserProofs.CoroutineLiveness.Program :=
  let instructionIndices := Array.range instructionCount.toNat
  {
    instructionCount := instructionCount.toNat
    variableCount := variableCount.toNat
    successors := instructionIndices.map fun instruction =>
      readRow context instruction.toUSize successorCount successorAt
    uses := instructionIndices.map fun instruction =>
      readMask context instruction.toUSize variableCount useCount useAt
    defs := instructionIndices.map fun instruction =>
      readMask context instruction.toUSize variableCount defCount defAt
  }

def outputWord (state : Array (Array Bool)) (instruction wordIndex variableCount : Nat) : UInt64 := Id.run do
  let mut bits := 0
  for offset in [:64] do
    let value := wordIndex * 64 + offset
    if value < variableCount && ParserProofs.CoroutineLiveness.stateBit state instruction value then
      bits := bits + 2 ^ offset
  return UInt64.ofNat bits

def run (context instructionCount variableCount : USize) : IO UInt64 := do
  let program := readProgram context instructionCount variableCount
  let liveIn := ParserProofs.CoroutineLiveness.solve program
  let liveOut := ParserProofs.CoroutineLiveness.liveOutState program liveIn
  for instruction in [:instructionCount.toNat] do
    for wordIndex in [:((variableCount.toNat + 63) / 64)] do
      let liveInWord := outputWord liveIn instruction wordIndex variableCount.toNat
      let liveOutWord := outputWord liveOut instruction wordIndex variableCount.toNat
      if liveInWord != 0 then
        writeWord context instruction.toUSize wordIndex.toUSize liveInWord 0
      if liveOutWord != 0 then
        writeWord context instruction.toUSize wordIndex.toUSize liveOutWord 1
  return 1

@[export kswiftk_lean_coroutine_liveness_compute]
def compute (context instructionCount variableCount : USize) : IO UInt64 :=
  run context instructionCount variableCount

end ParserProofs.Runtime.CoroutineLivenessFFI

end

section
/-
Record-shaped coroutine reachability scan for the generated word binding.
Input is the flat graph encoding: block count, then per row a length and the
successor ids. Invalid encodings yield valid = 0.
-/

namespace ParserProofs.Runtime.CoroutineReachabilityScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  order : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private partial def decodeRows (values : Array UInt64) (blockCount cursor : Nat) (graph : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
  if graph.size >= blockCount then some (graph, cursor) else
  if cursor >= values.size then none else
  let count := (inputAt values cursor).toNat
  let cursor := cursor + 1
  if count > values.size - cursor then none else
  let rec go (remaining : Nat) (cur : Nat) (row : List Nat) : Option (List Nat × Nat) :=
    match remaining with
    | 0 => some (row, cur)
    | n + 1 =>
      let target := (inputAt values cur).toNat
      if target >= blockCount then none
      else go n (cur + 1) (target :: row)
  match go count cursor [] with
  | none => none
  | some (row, cursor') => decodeRows values blockCount cursor' (graph.push row.reverse)

def decodeGraph (values : Array UInt64) : Option CoroutineReachability.Graph := do
  guard (values.size > 0)
  let blockCount := (inputAt values 0).toNat
  guard (blockCount < values.size)
  let (graph, cursor) ← decodeRows values blockCount 1 #[]
  guard (cursor == values.size)
  return graph

-- @describe word ParserProofs.Runtime.CoroutineReachabilityScan.run
def run (input : Input) : Result :=
  match decodeGraph input.values with
  | none => ⟨0, #[]⟩
  | some graph => ⟨1, ((CoroutineReachability.blockOrder graph).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.CoroutineReachabilityScan

end

section
/-
Record-shaped coroutine resume decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.CoroutineResumePlan

structure ResumeScalarInput where
  isFirstBlock : UInt8
  hasTransition : UInt8
  hasThrownResultSlot : UInt8
  isMutexAcquisition : UInt8
  hasOverrideSlot : UInt8
  hasPlanSlot : UInt8

structure ResumeScalarResult where
  needsDispatcherEntry : UInt8
  exceptionRoute : UInt8
  skipCancellationCheck : UInt8
  slotSource : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar ParserProofs.Runtime.CoroutineResumePlan.run
def run (input : ResumeScalarInput) : ResumeScalarResult :=
  let semantic : ParserProofs.ResumeInput := {
    isFirstBlock := boolOf input.isFirstBlock
    hasTransition := boolOf input.hasTransition
    hasThrownResultSlot := boolOf input.hasThrownResultSlot
    isMutexAcquisition := boolOf input.isMutexAcquisition
    hasOverrideSlot := boolOf input.hasOverrideSlot
    hasPlanSlot := boolOf input.hasPlanSlot
  }
  let routeTag : UInt8 := match ParserProofs.exceptionRoute semantic with
    | .copyIntoThrownSlot => 0
    | .exitContinuationAndRethrow => 1
  let sourceTag : UInt8 := match ParserProofs.slotSource semantic with
    | .none => 0
    | .plan => 1
    | .override => 2
  {
    needsDispatcherEntry := if ParserProofs.needsDispatcherEntry semantic then 1 else 0
    exceptionRoute := routeTag
    skipCancellationCheck := if ParserProofs.skipCancellationCheck semantic then 1 else 0
    slotSource := sourceTag
  }

end ParserProofs.Runtime.CoroutineResumePlan

end

section
/-
Record-shaped GC frame exit plan for the generated word binding.
-/

namespace ParserProofs.Runtime.GCFrameExit

structure Input where
  rootFrameInstalled : UInt8
  handoffReturn : UInt8
  exceptional : UInt8

structure Result where
  exitCount : UInt64
  handoffPending : UInt8
  events : Array UInt64

def eventCode : ParserProofs.GCFrameExitPlan.FrameExitEvent → UInt64
  | .frameLeave => 0
  | .shadowPop => 1
  | .stackTraceExit => 2
  | .returnValue => 3

-- @describe word ParserProofs.Runtime.GCFrameExit.run
def run (input : Input) : Result :=
  let plan := ParserProofs.GCFrameExitPlan.plan (input.rootFrameInstalled != 0) (input.handoffReturn != 0) (input.exceptional != 0)
  ⟨UInt64.ofNat plan.rootFrameExitCount,
   if plan.handoffPendingRoot then 1 else 0,
   (plan.events.map eventCode).toArray⟩

end ParserProofs.Runtime.GCFrameExit

end

section
/-
Record-shaped GC root clearance scan for the generated word binding.
Input is the flat encoding: [rootCount, candidateCount, valueCount,
candidates..., live flags..., slots...]. Invalid encodings yield valid = 0.
Output is the plan words (the original ABI prepended the count, which the
array length already carries).
-/

namespace ParserProofs.Runtime.GCRootClearanceScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  plan : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def natSlice (values : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => (inputAt values (start + index)).toNat

-- @describe word ParserProofs.Runtime.GCRootClearanceScan.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 3 then ⟨0, #[]⟩ else
  let rootCount := (inputAt values 0).toNat
  let candidateCount := (inputAt values 1).toNat
  let valueCount := (inputAt values 2).toNat
  if values.size != 3 + candidateCount + valueCount * 2 then ⟨0, #[]⟩ else
  let candidates := natSlice values 3 candidateCount
  let live := ((List.range valueCount).map fun index => inputAt values (3 + candidateCount + index) != 0).toArray
  let slots := (natSlice values (3 + candidateCount + valueCount) valueCount).toArray
  let plan := ParserProofs.GCRootClearance.clearancePlan candidates live slots rootCount
  ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.GCRootClearanceScan

end

section
/-
Record-shaped GC root frame slot assignment for the generated scan binding.
Input words are the parameter targets followed by the expression targets,
split by the fixed parameterCount. Output: the assignment words
(target << 32 | slot) in order — parameters then expressions —
in the trailing array.
-/

namespace ParserProofs.Runtime.GCRootFramePlan

structure Input where
  words : Array UInt64
  parameterCount : UInt64
  expressionCount : UInt64

structure Result where
  assignments : Array UInt64

private def encodeAssignment (target : UInt64) (slot : Nat) : UInt64 :=
  ((target &&& 0xFFFFFFFF) <<< 32) ||| slot.toUInt64

-- @describe word ParserProofs.Runtime.GCRootFramePlan.run
def run (input : Input) : Result :=
  let parameterCount := input.parameterCount.toNat
  let expressionCount := input.expressionCount.toNat
  let parameters := input.words.extract 0 parameterCount
  let expressions := input.words.extract parameterCount (parameterCount + expressionCount)
  let parameterAssignments := (List.range parameterCount).map fun ordinal =>
    encodeAssignment (parameters.getD ordinal 0) (ParserProofs.GCRootFramePlan.parameterSlot ordinal)
  let expressionAssignments := (List.range expressionCount).map fun ordinal =>
    encodeAssignment (expressions.getD ordinal 0) (ParserProofs.GCRootFramePlan.expressionSlot parameterCount ordinal)
  ⟨(parameterAssignments ++ expressionAssignments).toArray⟩

end ParserProofs.Runtime.GCRootFramePlan

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootLivenessFFI

@[extern "kswiftk_lean_gc_root_liveness_input"]
opaque input (context index : USize) : UInt64

@[extern "kswiftk_lean_gc_root_liveness_get"]
opaque getWord (context : USize) (live : Bool) (index : USize) : IO UInt64

@[extern "kswiftk_lean_gc_root_liveness_set"]
opaque setWord (context : USize) (live : Bool) (index : USize) (word : UInt64) : IO Unit

def transfer (gen kill liveOut : UInt64) : UInt64 := gen ||| (liveOut &&& ~~~kill)

theorem transfer_bit (gen kill liveOut : UInt64) (i : Nat) (h : i < 64) :
    (transfer gen kill liveOut).toBitVec.getLsbD i =
      (gen.toBitVec.getLsbD i || (liveOut.toBitVec.getLsbD i && !kill.toBitVec.getLsbD i)) := by
  simp [transfer, UInt64.toBitVec_or, UInt64.toBitVec_and,
    UInt64.toBitVec_not, BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not, h]

private partial def propagate (ctx : USize) (succ pred : Array (Array Nat))
    (words : Nat) (initial : Array Nat) : IO Unit := do
  let mut pending := initial
  let mut queued := Array.replicate succ.size true
  let size := succ.size * words
  while !pending.isEmpty do
    let b := pending.back!
    pending := pending.pop
    queued := queued.set! b false
    let mut changed := false
    for w in [:words] do
      let idx := (b * words + w).toUSize
      let mut liveOut := 0
      for s in succ[b]! do
        liveOut := liveOut ||| (← getWord ctx true (s * words + w).toUSize)
      let liveIn := transfer (← getWord ctx false idx) (← getWord ctx false (size.toUSize + idx)) liveOut
      setWord ctx true (size.toUSize + idx) liveOut
      if liveIn != (← getWord ctx true idx) then
        changed := true
        setWord ctx true idx liveIn
    if changed then
      for p in pred[b]! do
        if !queued[p]! then
          queued := queued.set! p true
          pending := pending.push p

-- Input: block count, root count, then successor count, successors, event count and events per block.
-- Each event is twice a root index plus 0 for a use or 1 for a definition, in instruction order.
-- Both buffers store block-major rows, with all gen/live-in rows before all kill/live-out rows.
@[export kswiftk_lean_gc_root_liveness_compute]
def compute (ctx count : USize) : IO UInt64 := do
  let blocks := (input ctx 0).toNat
  let roots := (input ctx 1).toNat
  let words := (roots + 63) / 64
  let size := blocks * words
  let mut cursor := 2
  let mut succ := Array.replicate blocks #[]
  let mut pred := Array.replicate blocks #[]
  for b in [:blocks] do
    if cursor >= count.toNat then return (18446744073709551615 : UInt64)
    let edges := (input ctx cursor.toUSize).toNat
    cursor := cursor + 1
    if cursor + edges >= count.toNat then return (18446744073709551615 : UInt64)
    for _ in [:edges] do
      let s := (input ctx cursor.toUSize).toNat
      cursor := cursor + 1
      if s >= blocks then return (18446744073709551615 : UInt64)
      succ := succ.modify b (·.push s)
      pred := pred.modify s (·.push b)
    let events := (input ctx cursor.toUSize).toNat
    cursor := cursor + 1
    if cursor + events > count.toNat then return (18446744073709551615 : UInt64)
    for _ in [:events] do
      let event := input ctx cursor.toUSize
      cursor := cursor + 1
      let bit := (event >>> 1).toNat
      if bit >= roots then return (18446744073709551615 : UInt64)
      let idx := (b * words + bit / 64).toUSize
      let mask := (1 : UInt64) <<< (bit % 64).toUInt64
      let killIdx := size.toUSize + idx
      let kill ← getWord ctx false killIdx
      if event &&& 1 == 1 then
        setWord ctx false killIdx (kill ||| mask)
      else if kill &&& mask == 0 then
        setWord ctx false idx ((← getWord ctx false idx) ||| mask)
  if cursor != count.toNat then return (18446744073709551615 : UInt64)
  propagate ctx succ pred words (Array.range blocks)
  return (2 * size).toUInt64

end ParserProofs.Runtime.GCRootLivenessFFI

end

section

namespace ParserProofs.Runtime.SuspensionContexts

structure ScanInput where
  values : Array UInt64
  functionIsSuspend : Bool

structure ScanResult where
  valid : Bool
  allowed : Bool

private def decodeLambda (word : UInt64) : Option ParserProofs.SuspensionContexts.LambdaFacts :=
  if word <= 3 then
    some {
      suppliesSuspension := word &&& 1 != 0
      inheritsInline := word &&& 2 != 0
    }
  else
    none

private def decodeLambdas : List UInt64 → Option (List ParserProofs.SuspensionContexts.LambdaFacts)
  | [] => some []
  | word :: rest =>
    match decodeLambda word, decodeLambdas rest with
    | some lambda, some tail => some (lambda :: tail)
    | _, _ => none

-- @describe word ParserProofs.Runtime.SuspensionContexts.run
def run (input : ScanInput) : ScanResult :=
  match decodeLambdas input.values.toList with
  | some lambdas =>
    {
      valid := true
      allowed := ParserProofs.SuspensionContexts.allowsSuspension input.functionIsSuspend lambdas
    }
  | none => { valid := false, allowed := false }

end ParserProofs.Runtime.SuspensionContexts

end
