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
  values.getD index 0

private def decodeRows (values : Array UInt64) (blockCount cursor : Nat) (graph : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
  if _h : graph.size >= blockCount then some (graph, cursor) else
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
  do
    let (row, cursor') ← go count cursor []
    decodeRows values blockCount cursor' (graph.push row.reverse)
termination_by blockCount - graph.size
decreasing_by simp; omega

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
  isFirstBlock : Bool
  hasTransition : Bool
  hasThrownResultSlot : Bool
  isMutexAcquisition : Bool
  hasOverrideSlot : Bool
  hasPlanSlot : Bool

structure ResumeScalarResult where
  needsDispatcherEntry : Bool
  exceptionRoute : ParserProofs.ExceptionRoute
  skipCancellationCheck : Bool
  slotSource : ParserProofs.SlotSource

-- @describe scalar ParserProofs.Runtime.CoroutineResumePlan.run
def run (input : ResumeScalarInput) : ResumeScalarResult :=
  let semantic : ParserProofs.ResumeInput := {
    isFirstBlock := input.isFirstBlock
    hasTransition := input.hasTransition
    hasThrownResultSlot := input.hasThrownResultSlot
    isMutexAcquisition := input.isMutexAcquisition
    hasOverrideSlot := input.hasOverrideSlot
    hasPlanSlot := input.hasPlanSlot
  }
  {
    needsDispatcherEntry := ParserProofs.needsDispatcherEntry semantic
    exceptionRoute := ParserProofs.exceptionRoute semantic
    skipCancellationCheck := ParserProofs.skipCancellationCheck semantic
    slotSource := ParserProofs.slotSource semantic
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
  | .frameExit => 0
  | .returnValue => 1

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
  values.getD index 0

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
    UInt64.toBitVec_not, h]

-- A transfer step is monotone in every live-out bit: gen and kill are
-- fixed while propagation runs, and successors contribute by bitwise union.
theorem transfer_mono_bit (gen kill old new : UInt64) (i : Nat) (h : i < 64)
    (monotone : old.toBitVec.getLsbD i = true → new.toBitVec.getLsbD i = true) :
    (transfer gen kill old).toBitVec.getLsbD i = true →
      (transfer gen kill new).toBitVec.getLsbD i = true := by
  rw [transfer_bit gen kill old i h, transfer_bit gen kill new i h]
  cases hg : gen.toBitVec.getLsbD i <;> cases hk : kill.toBitVec.getLsbD i <;>
    cases ho : old.toBitVec.getLsbD i <;> cases hn : new.toBitVec.getLsbD i <;>
    simp_all

-- The runtime checks that each replacement is a superset of the prior word.
-- A distinct superset necessarily introduces at least one previously unset bit.
theorem strictGrowthBit (old new : UInt64) (subset : old &&& ~~~new = 0)
    (changed : old ≠ new) :
    ∃ i : Nat, i < 64 ∧ old.toBitVec.getLsbD i = false ∧ new.toBitVec.getLsbD i = true := by
  apply Classical.byContradiction
  intro noGrowth
  apply changed
  apply UInt64.toBitVec_inj.mp
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  have removed := congrArg (fun w : UInt64 => w.toBitVec.getLsbD i) subset
  simp [UInt64.toBitVec_and, UInt64.toBitVec_not, hi] at removed
  cases ho : old.toBitVec.getLsbD i <;> cases hn : new.toBitVec.getLsbD i <;>
    simp_all

private def wordWeight (word : UInt64) : Nat → Nat
  | 0 => 0
  | n + 1 => wordWeight word n + if word.toBitVec.getLsbD n then 1 else 0

private theorem wordWeight_bound (word : UInt64) : ∀ n, wordWeight word n ≤ n := by
  intro n
  induction n with
  | zero => simp [wordWeight]
  | succ n ih =>
    cases h : word.toBitVec.getLsbD n <;> simp_all [wordWeight] <;> omega

private theorem wordWeight_mono (old new : UInt64) : ∀ n,
    (∀ i, i < n → old.toBitVec.getLsbD i = true → new.toBitVec.getLsbD i = true) →
    wordWeight old n ≤ wordWeight new n := by
  intro n
  induction n with
  | zero => intro _; simp [wordWeight]
  | succ n ih =>
    intro subset
    have hPrefix := ih (by intro i hi bit; exact subset i (by omega) bit)
    have last := subset n (by omega)
    cases ho : old.toBitVec.getLsbD n <;> cases hn : new.toBitVec.getLsbD n <;>
      simp_all [wordWeight] <;> omega

private theorem wordWeight_strict (old new : UInt64) : ∀ n,
    (∀ i, i < n → old.toBitVec.getLsbD i = true → new.toBitVec.getLsbD i = true) →
    (∃ i, i < n ∧ old.toBitVec.getLsbD i = false ∧ new.toBitVec.getLsbD i = true) →
    wordWeight old n < wordWeight new n := by
  intro n
  induction n with
  | zero => intro _ witness; obtain ⟨_, hi, _, _⟩ := witness; omega
  | succ n ih =>
    intro subset witness
    obtain ⟨i, hi, ho, hn⟩ := witness
    have hPrefix := wordWeight_mono old new n (by intro j hj bit; exact subset j (by omega) bit)
    by_cases last : i = n
    · subst i
      simp [wordWeight, ho, hn]
      omega
    · have strict := ih (by intro j hj bit; exact subset j (by omega) bit)
          ⟨i, by omega, ho, hn⟩
      have lastBit := subset n (by omega)
      cases ho' : old.toBitVec.getLsbD n <;> cases hn' : new.toBitVec.getLsbD n <;>
        simp_all [wordWeight] <;> omega

private theorem subsetBit (old new : UInt64) (subset : old &&& ~~~new = 0)
    (i : Nat) (hi : i < 64) :
    old.toBitVec.getLsbD i = true → new.toBitVec.getLsbD i = true := by
  have removed := congrArg (fun w : UInt64 => w.toBitVec.getLsbD i) subset
  simp [UInt64.toBitVec_and, UInt64.toBitVec_not, hi] at removed
  cases ho : old.toBitVec.getLsbD i <;> cases hn : new.toBitVec.getLsbD i <;> simp_all

private def liveWeight : List UInt64 → Nat
  | [] => 0
  | word :: rest => wordWeight word 64 + liveWeight rest

private theorem liveWeight_bound (words : List UInt64) :
    liveWeight words ≤ words.length * 64 := by
  induction words with
  | nil => simp [liveWeight]
  | cons word rest ih =>
    have bound := wordWeight_bound word 64
    simp only [liveWeight, List.length_cons, Nat.add_mul]
    omega

private theorem liveWeight_append (left right : List UInt64) :
    liveWeight (left ++ right) = liveWeight left + liveWeight right := by
  induction left with
  | nil => simp [liveWeight]
  | cons word rest ih => simp [liveWeight, ih, Nat.add_assoc]

private theorem replaceWordIncreasesWeight (before after : List UInt64) (old new : UInt64)
    (subset : old &&& ~~~new = 0) (changed : old ≠ new) :
    liveWeight (before ++ old :: after) < liveWeight (before ++ new :: after) := by
  have progress := wordWeight_strict old new 64 (subsetBit old new subset)
    (strictGrowthBit old new subset changed)
  simp only [liveWeight_append, liveWeight]
  omega

-- A run that records the initial weight and a strictly larger weight after
-- every changed iteration has at most capacity + 1 observations.
private theorem strictRunBound (weights : List Nat) (capacity : Nat)
    (progress : weights.Pairwise (· < ·)) (bounded : ∀ weight ∈ weights, weight ≤ capacity) :
    weights.length ≤ capacity + 1 := by
  have distinct : weights.Nodup := progress.imp (fun h => Nat.ne_of_lt h)
  have subset : weights ⊆ List.range (capacity + 1) :=
    fun weight present => List.mem_range.mpr (by have := bounded weight present; omega)
  simpa using distinct.length_le_of_subset subset

-- Each successful changed iteration adds at least one live-in bit. In the
-- actual bridge those words are zero-initialized, retained, and never reset.
-- There are only (block count * words * 64) such bits. Count changed
-- iterations conservatively, by one each, not an arbitrary iteration cap.
-- A malformed/nonmonotone foreign state or exhausted progress bound fails the
-- entire result, never allowing partially computed liveness to be consumed.
private def propagate (ctx : USize) (succ pred : Array (Array Nat))
    (words remainingChanges : Nat) (pending : Array Nat) (queued : Array Bool) : IO Bool := do
  if empty : pending.isEmpty then return true
  else
    let b := pending.back!
    let rest := pending.pop
    let mut queued := queued.set! b false
    let size := succ.size * words
    let mut changed := false
    for w in [:words] do
      let idx := (b * words + w).toUSize
      let mut liveOut := 0
      for s in succ[b]! do
        liveOut := liveOut ||| (← getWord ctx true (s * words + w).toUSize)
      let liveIn := transfer (← getWord ctx false idx) (← getWord ctx false (size.toUSize + idx)) liveOut
      setWord ctx true (size.toUSize + idx) liveOut
      let old ← getWord ctx true idx
      if liveIn != old then
        if old &&& ~~~liveIn != 0 then return false
        changed := true
        setWord ctx true idx liveIn
    if changed then
      if haveChange : remainingChanges > 0 then
        let mut next := rest
        for p in pred[b]! do
          if !queued[p]! then
            queued := queued.set! p true
            next := next.push p
        propagate ctx succ pred words (remainingChanges - 1) next queued
      else return false
    else
      propagate ctx succ pred words remainingChanges rest queued
termination_by (remainingChanges, pending.size)
decreasing_by
  · exact Prod.Lex.left _ _ (Nat.sub_lt haveChange (by decide))
  · apply Prod.Lex.right
    have nonempty : pending.size ≠ 0 := fun zero => empty (Array.isEmpty_iff_size_eq_zero.mpr zero)
    simp only [Array.size_pop]
    omega

-- Input: block count, root count, then successor count, successors, event count and events per block.
-- Each event is twice a root index plus 0 for a use or 1 for a definition, in instruction order.
-- Both buffers store block-major rows, with all gen/live-in rows before all kill/live-out rows.
-- @describe borrowedMultiQueryScan ParserProofs.Runtime.GCRootLivenessFFI.compute ParserProofs.Runtime.GCRootLivenessFFI.input ParserProofs.Runtime.GCRootLivenessFFI.getWord ParserProofs.Runtime.GCRootLivenessFFI.setWord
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
  unless ← propagate ctx succ pred words (size * 64) (Array.range blocks) (Array.replicate blocks true) do
    return (18446744073709551615 : UInt64)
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
