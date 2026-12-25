import Std.Data.HashSet.Basic

set_option warningAsError true

section
set_option warningAsError true

namespace ParserProofs.CoroutineLiveness

structure Program where
  instructionCount : Nat
  variableCount : Nat
  successors : Array (Array Nat)
  uses : Array (Array Bool)
  defs : Array (Array Bool)

def rowAt (rows : Array (Array Nat)) (instruction : Nat) : Array Nat :=
  rows.getD instruction #[]

def stateBit (state : Array (Array Bool)) (instruction value : Nat) : Bool :=
  (state.getD instruction #[]).getD value false

def maskBit (rows : Array (Array Bool)) (instruction value : Nat) : Bool :=
  (rows.getD instruction #[]).getD value false

def liveOutBit (program : Program) (state : Array (Array Bool))
    (instruction value : Nat) : Bool :=
  (rowAt program.successors instruction).any fun successor =>
    successor < program.instructionCount && value < program.variableCount &&
      stateBit state successor value

def transferBit (program : Program) (state : Array (Array Bool))
    (instruction value : Nat) : Bool :=
  let uses := maskBit program.uses instruction value
  let defs := maskBit program.defs instruction value
  uses || (!defs && liveOutBit program state instruction value)

def step (program : Program) (state : Array (Array Bool)) : Array (Array Bool) :=
  Array.ofFn (fun (instruction : Fin program.instructionCount) =>
    Array.ofFn (fun (value : Fin program.variableCount) =>
      transferBit program state instruction.val value.val))

def stateShape (program : Program) (state : Array (Array Bool)) : Prop :=
  state.size = program.instructionCount ∧
    ∀ instruction, instruction < program.instructionCount →
      (state.getD instruction #[]).size = program.variableCount

abbrev State (program : Program) := {state : Array (Array Bool) // stateShape program state}

def emptyValues (program : Program) : Array (Array Bool) :=
  Array.ofFn (fun (_ : Fin program.instructionCount) => Array.replicate program.variableCount false)

theorem stateShape_step (program : Program) (state : State program) :
    stateShape program (step program state.val) := by
  constructor
  · simp [step]
  · intro instruction hInstruction
    simp [step, hInstruction]

def stepState (program : Program) (state : State program) : State program :=
  ⟨step program state.val, stateShape_step program state⟩

theorem getD_set {α : Type} (values : Array α) (index target : Nat) (value fallback : α)
    (hIndex : index < values.size) :
    (values.set index value hIndex).getD target fallback =
      if index = target then value else values.getD target fallback := by
  by_cases hTarget : target < values.size
  · simp [Array.getD, hTarget, Array.getElem_set]
  · have hNe : index ≠ target := by
      intro hEq
      subst target
      exact hTarget hIndex
    simp [Array.getD, hTarget, Array.size_set hIndex, hNe]

def replaceInstructionState (program : Program) (state : State program)
    (instruction : Fin program.instructionCount) : State program :=
  let row := Array.ofFn (fun (value : Fin program.variableCount) =>
    transferBit program state.val instruction.val value.val)
  let hIndex : instruction.val < state.val.size := by
    simp [state.property.1]
  ⟨state.val.set instruction.val row hIndex, by
    constructor
    · simp [state.property.1]
    · intro index hInstruction
      by_cases hSame : instruction.val = index
      · subst index
        have hRow : row.size = program.variableCount := by simp [row]
        simpa [Array.getD, hIndex] using hRow
      · have hRow := state.property.2 index hInstruction
        simpa [hSame] using hRow⟩

def reverseSweepAux (program : Program) :
    (count : Nat) → count ≤ program.instructionCount → State program → State program
  | 0, _, state => state
  | count + 1, hCount, state =>
      reverseSweepAux program count (Nat.le_of_succ_le hCount)
        (replaceInstructionState program state ⟨count, Nat.lt_of_succ_le hCount⟩)

def reverseSweepState (program : Program) (state : State program) : State program :=
  reverseSweepAux program program.instructionCount (Nat.le_refl program.instructionCount) state

def emptyState (program : Program) : State program :=
  ⟨emptyValues program, by
    constructor
    · simp [emptyValues]
    · intro instruction hInstruction
      simp [emptyValues, hInstruction]⟩

def stateLe (program : Program) (left right : State program) : Prop :=
  ∀ instruction, instruction < program.instructionCount →
    ∀ value, value < program.variableCount →
      stateBit left.val instruction value = true → stateBit right.val instruction value = true

theorem stateLe_refl (program : Program) (state : State program) : stateLe program state state := by
  intro instruction _ value _ h
  exact h

theorem stateLe_trans (program : Program) {first second third : State program}
    (hFirst : stateLe program first second) (hSecond : stateLe program second third) :
    stateLe program first third := by
  intro instruction hInstruction value hValue hLive
  exact hSecond instruction hInstruction value hValue (hFirst instruction hInstruction value hValue hLive)

theorem stateLe_antisymm (program : Program) {left right : State program}
    (hLeft : stateLe program left right) (hRight : stateLe program right left) : left = right := by
  apply Subtype.ext
  apply Array.ext
  · exact left.property.1.trans right.property.1.symm
  · intro instruction hLeftIndex hRightIndex
    have hInstruction : instruction < program.instructionCount := by
      simpa [left.property.1] using hLeftIndex
    have hLeftRowSize := left.property.2 instruction hInstruction
    have hRightRowSize := right.property.2 instruction hInstruction
    have hLeftRowSizeActual : left.val[instruction].size = program.variableCount := by
      simpa [Array.getD, hLeftIndex] using hLeftRowSize
    have hRightRowSizeActual : right.val[instruction].size = program.variableCount := by
      simpa [Array.getD, hRightIndex] using hRightRowSize
    apply Array.ext
    · exact hLeftRowSizeActual.trans hRightRowSizeActual.symm
    · intro value hLeftValue hRightValue
      have hValue : value < program.variableCount := by
        simpa [hLeftRowSizeActual] using hLeftValue
      have hAB := hLeft instruction hInstruction value hValue
      have hBA := hRight instruction hInstruction value hValue
      cases hLeftBit : stateBit left.val instruction value <;>
        cases hRightBit : stateBit right.val instruction value <;>
        simp_all [stateBit]

theorem transferBit_mono (program : Program) {left right : State program}
    (hLeft : stateLe program left right) (instruction value : Nat)
    (hValue : value < program.variableCount)
    (hLive : transferBit program left.val instruction value = true) :
    transferBit program right.val instruction value = true := by
  unfold transferBit at hLive ⊢
  simp only [Bool.or_eq_true, Bool.and_eq_true] at hLive ⊢
  rcases hLive with hUse | ⟨hNotDef, hOutLeft⟩
  · exact Or.inl hUse
  · right
    refine ⟨hNotDef, ?_⟩
    simp only [liveOutBit, Array.any_eq_true] at hOutLeft ⊢
    obtain ⟨successor, hSuccessor, hSuccessorLive⟩ := hOutLeft
    refine ⟨successor, hSuccessor, ?_⟩
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hSuccessorLive
    rcases hSuccessorLive with ⟨⟨hSuccessorBound, _⟩, hSuccessorLiveLeft⟩
    have hSuccessorLiveRight :=
      hLeft _ hSuccessorBound value hValue hSuccessorLiveLeft
    simp [hSuccessorBound, hValue, hSuccessorLiveRight]

theorem stepState_mono (program : Program) {left right : State program}
    (h : stateLe program left right) : stateLe program (stepState program left) (stepState program right) := by
  intro instruction hInstruction value hValue hLive
  have hTransfer : transferBit program left.val instruction value = true := by
    simpa [stateBit, stepState, step, Array.getD, hInstruction, hValue] using hLive
  have hTransferRight := transferBit_mono program h instruction value hValue hTransfer
  simpa [stateBit, stepState, step, Array.getD, hInstruction, hValue] using hTransferRight

theorem replaceInstructionState_mono (program : Program) {left right : State program}
    (h : stateLe program left right) (instruction : Fin program.instructionCount) :
    stateLe program (replaceInstructionState program left instruction)
      (replaceInstructionState program right instruction) := by
  intro index hInstruction value hValue hLive
  have hLeftIndex : instruction.val < left.val.size := by
    simp [left.property.1]
  have hRightIndex : instruction.val < right.val.size := by
    simp [right.property.1]
  by_cases hSame : instruction.val = index
  · subst index
    have hTransfer : transferBit program left.val instruction.val value = true := by
      simpa [stateBit, replaceInstructionState, getD_set, Array.getElem_ofFn,
        hLeftIndex, hValue] using hLive
    have hTransferRight := transferBit_mono program h instruction.val value hValue hTransfer
    simpa [stateBit, replaceInstructionState, getD_set, Array.getElem_ofFn,
      hRightIndex, hValue] using hTransferRight
  · have hOriginal : stateBit left.val index value = true := by
      simpa [stateBit, replaceInstructionState, getD_set, hSame, hLeftIndex] using hLive
    have hOriginalRight := h index hInstruction value hValue hOriginal
    simpa [stateBit, replaceInstructionState, getD_set, hSame, hRightIndex] using hOriginalRight

theorem reverseSweepAux_mono (program : Program) :
    ∀ count (hCount : count ≤ program.instructionCount) {left right : State program},
      stateLe program left right →
        stateLe program (reverseSweepAux program count hCount left)
          (reverseSweepAux program count hCount right) := by
  intro count
  induction count with
  | zero =>
      intro _ left right h
      exact h
  | succ count ih =>
      intro hCount left right h
      apply ih (Nat.le_of_succ_le hCount)
      exact replaceInstructionState_mono program h ⟨count, Nat.lt_of_succ_le hCount⟩

theorem reverseSweepState_mono (program : Program) {left right : State program}
    (h : stateLe program left right) :
    stateLe program (reverseSweepState program left) (reverseSweepState program right) :=
  reverseSweepAux_mono program program.instructionCount
    (Nat.le_refl program.instructionCount) h

theorem stateLe_empty (program : Program) (state : State program) : stateLe program (emptyState program) state := by
  intro instruction hInstruction value hValue hLive
  simp [emptyState, emptyValues, stateBit, hInstruction, hValue] at hLive

def ProgressState (program : Program) :=
  {state : State program // stateLe program state (reverseSweepState program state)}

instance (program : Program) : DecidableEq (ProgressState program) := by
  unfold ProgressState
  infer_instance

def advance (program : Program) (state : ProgressState program) : ProgressState program :=
  ⟨reverseSweepState program state.val, reverseSweepState_mono program state.property⟩

def initialProgressState (program : Program) : ProgressState program :=
  ⟨emptyState program, stateLe_empty program _⟩

namespace FiniteFixpoint

def run {α : Type} [DecidableEq α] (step : α → α) : Nat → α → α
  | 0, state => state
  | fuel + 1, state =>
      let next := step state
      if next = state then state else run step fuel next

end FiniteFixpoint

def iterationBound (program : Program) : Nat :=
  program.instructionCount * program.variableCount + 1

def fixedProgress (program : Program) : ProgressState program :=
  FiniteFixpoint.run (advance program) (iterationBound program) (initialProgressState program)

def solve (program : Program) : Array (Array Bool) :=
  (fixedProgress program).val.val

def liveOutState (program : Program) (liveIn : Array (Array Bool)) : Array (Array Bool) :=
  Array.ofFn (fun (instruction : Fin program.instructionCount) =>
    Array.ofFn (fun (value : Fin program.variableCount) =>
      liveOutBit program liveIn instruction.val value.val))

end ParserProofs.CoroutineLiveness

end

section
namespace ParserProofs.CoroutineReachability

abbrev Graph := Array (List Nat)

def successors (graph : Graph) (block : Nat) : List Nat :=
  graph[block]?.getD []

inductive Reachable (graph : Graph) : Nat → Prop where
  | entry : 0 < graph.size → Reachable graph 0
  | edge : Reachable graph source → target ∈ successors graph source →
      target < graph.size → Reachable graph target

inductive ReachableFrom (graph : Graph) (roots : List Nat) : Nat → Prop where
  | root : block ∈ roots → block < graph.size → ReachableFrom graph roots block
  | edge : ReachableFrom graph roots source → target ∈ successors graph source →
      target < graph.size → ReachableFrom graph roots target

theorem reachableFrom_entry_iff {graph : Graph} {block : Nat} :
    ReachableFrom graph [0] block ↔ Reachable graph block := by
  constructor
  · intro h
    induction h with
    | @root block member bound =>
      have eq : block = 0 := by simpa using member
      subst_vars
      exact .entry bound
    | edge _ edge bound ih => exact .edge ih edge bound
  · intro h
    induction h with
    | entry bound => exact .root (by simp) bound
    | edge _ edge bound ih => exact .edge ih edge bound

private def Marked (visited : Array Bool) (block : Nat) : Prop :=
  visited[block]? = some true

private def Covered (pending : List Nat) (visited : Array Bool) (block : Nat) : Prop :=
  Marked visited block ∨ block ∈ pending

theorem mark_decreases {visited : Array Bool} {block : Nat}
    (bound : block < visited.size) (unseen : visited[block] = false) :
    (visited.set block true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, ite_true] using Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[block] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, ite_true, Nat.add_zero]
  omega

-- Expanding a block removes one false mark. Skipping a repeat removes one work item.
def visit (graph : Graph) (accepts : Nat → Bool) (pending : List Nat)
    (visited : Array Bool) : Array Bool × Option Nat :=
  match pending with
  | [] => (visited, none)
  | block :: rest =>
    if bound : block < visited.size then
      if unseen : visited[block] = false then
        if accepts block then
          (visited, some block)
        else
          visit graph accepts (successors graph block ++ rest) (visited.set block true)
      else
        visit graph accepts rest visited
    else
      visit graph accepts rest visited
termination_by (visited.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

private structure Invariant (graph : Graph) (roots : List Nat) (pending : List Nat) (visited : Array Bool) : Prop where
  size : visited.size = graph.size
  rootsCovered : ∀ root, root ∈ roots → root < graph.size → Covered pending visited root
  sound : ∀ {block}, Covered pending visited block → block < graph.size → ReachableFrom graph roots block
  closed : ∀ {source target}, Marked visited source → target ∈ successors graph source →
    target < graph.size → Covered pending visited target

private theorem marked_set {visited : Array Bool} {block other : Nat}
    (bound : block < visited.size) :
    Marked (visited.set block true) other ↔ other = block ∨ Marked visited other := by
  by_cases equal : other = block
  · subst other
    simp [Marked, bound]
  · simp [Marked, Array.getElem?_set_ne bound (Ne.symm equal), equal]

private theorem Invariant.expand {graph : Graph} {roots : List Nat} {block : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant graph roots (block :: rest) visited) (bound : block < visited.size) :
    Invariant graph roots (successors graph block ++ rest) (visited.set block true) := by
  have advance {other : Nat} (covered : Covered (block :: rest) visited other) :
      Covered (successors graph block ++ rest) (visited.set block true) other := by
    simp only [Covered, marked_set bound, List.mem_cons, List.mem_append] at *
    rcases covered with marked | equal | pending
    · exact Or.inl (Or.inr marked)
    · exact Or.inl (Or.inl equal)
    · exact Or.inr (Or.inr pending)
  have reached : ReachableFrom graph roots block :=
    inv.sound (Or.inr (by simp)) (inv.size ▸ bound)
  refine ⟨by simpa using inv.size, fun root member bound => advance (inv.rootsCovered root member bound), ?_, ?_⟩
  · intro other covered valid
    simp only [Covered, marked_set bound, List.mem_append] at covered
    rcases covered with (equal | marked) | edge | pending
    · exact equal ▸ reached
    · exact inv.sound (Or.inl marked) valid
    · exact .edge reached edge valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    rcases (marked_set bound).mp marked with equal | old
    · exact Or.inr (List.mem_append_left _ (equal ▸ edge))
    · exact advance (inv.closed old edge valid)

private theorem Invariant.skip {graph : Graph} {roots : List Nat} {block : Nat} {rest : List Nat} {visited : Array Bool}
    (inv : Invariant graph roots (block :: rest) visited)
    (already : block < graph.size → Marked visited block) : Invariant graph roots rest visited := by
  have discard {other : Nat} (valid : other < graph.size)
      (covered : Covered (block :: rest) visited other) : Covered rest visited other := by
    rcases covered with marked | pending
    · exact Or.inl marked
    · rcases List.mem_cons.mp pending with equal | tail
      · exact Or.inl (equal ▸ already (equal ▸ valid))
      · exact Or.inr tail
  refine ⟨inv.size, fun root member bound => discard bound (inv.rootsCovered root member bound), ?_, ?_⟩
  · intro other covered valid
    rcases covered with marked | pending
    · exact inv.sound (Or.inl marked) valid
    · exact inv.sound (Or.inr (List.mem_cons_of_mem _ pending)) valid
  · intro source target marked edge valid
    exact discard valid (inv.closed marked edge valid)

private theorem visit_invariant (graph : Graph) (roots : List Nat) (pending : List Nat) (visited : Array Bool) :
    Invariant graph roots pending visited → Invariant graph roots [] (visit graph (fun _ => false) pending visited).1 := by
  fun_induction visit with
  | case1 visited => exact id
  | case2 visited block rest bound unseen matched =>
    simp at matched
  | case3 visited block rest bound unseen _ ih =>
    intro inv
    exact ih (inv.expand bound)
  | case4 visited block rest bound seen ih =>
    intro inv
    have marked := Bool.of_not_eq_false seen
    exact ih (inv.skip (fun _ => by simpa [Marked, bound] using marked))
  | case5 visited block rest bound ih =>
    intro inv
    exact ih (inv.skip (fun valid => (bound (inv.size.symm ▸ valid)).elim))

private theorem visit_selected (graph : Graph) (roots : List Nat) (accepts : Nat → Bool) (pending : List Nat)
    (visited : Array Bool) (selected : Nat) :
    Invariant graph roots pending visited →
    (visit graph accepts pending visited).2 = some selected →
    ReachableFrom graph roots selected ∧ accepts selected = true := by
  fun_induction visit with
  | case1 visited => simp
  | case2 visited block rest bound unseen accepted =>
    intro inv found
    have equal : block = selected := by
      simpa using found
    subst selected
    exact ⟨inv.sound (Or.inr (by simp)) (inv.size ▸ bound), accepted⟩
  | case3 visited block rest bound unseen rejected ih =>
    intro inv found
    exact ih (inv.expand bound) found
  | case4 visited block rest bound seen ih =>
    intro inv found
    have marked := Bool.of_not_eq_false seen
    exact ih (inv.skip (fun _ => by simpa [Marked, bound] using marked)) found
  | case5 visited block rest bound ih =>
    intro inv found
    exact ih (inv.skip (fun valid => (bound (inv.size.symm ▸ valid)).elim)) found

def initial (graph : Graph) : Array Bool :=
  Array.replicate graph.size false

private theorem initial_invariant (graph : Graph) (roots : List Nat) :
    Invariant graph roots roots (initial graph) := by
  refine ⟨by simp [initial], fun _ member _ => Or.inr member, ?_, ?_⟩
  · intro block covered valid
    rcases covered with marked | pending
    · simp [Marked, initial, valid] at marked
    · exact .root pending valid
  · intro source target marked
    by_cases valid : source < graph.size <;> simp [Marked, initial, valid] at marked

def firstDepthFirstMatch (graph : Graph) (accepts : Nat → Bool) : Option Nat :=
  (visit graph accepts [0] (initial graph)).2

theorem firstDepthFirstMatch_selected {graph : Graph} {accepts : Nat → Bool} {selected : Nat}
    (found : firstDepthFirstMatch graph accepts = some selected) :
    Reachable graph selected ∧ accepts selected = true := by
  have h := visit_selected graph [0] accepts [0] (initial graph) selected
    (initial_invariant graph [0]) found
  exact ⟨reachableFrom_entry_iff.mp h.1, h.2⟩

def reachableMask (graph : Graph) (roots : List Nat) : Array Bool :=
  (visit graph (fun _ => false) roots (initial graph)).1


-- Resume labels follow the original CFG numbering.
def blockOrder (graph : Graph) : List Nat :=
  let visited := reachableMask graph [0]
  (List.range graph.size).filter fun block => visited[block]?.getD false

theorem mem_reachableMask (graph : Graph) (roots : List Nat) (block : Nat) :
    (reachableMask graph roots)[block]?.getD false = true ↔ ReachableFrom graph roots block := by
  have inv : Invariant graph roots [] (reachableMask graph roots) :=
    visit_invariant graph roots roots (initial graph) (initial_invariant graph roots)
  have mark_iff {i : Nat} (valid : i < graph.size) :
      (reachableMask graph roots)[i]?.getD false = true ↔
      Marked (reachableMask graph roots) i := by
    simp [Marked, show i < (reachableMask graph roots).size from inv.size.symm ▸ valid]
  constructor
  · intro mark
    by_cases valid : block < graph.size
    · exact inv.sound (Or.inl ((mark_iff valid).mp mark)) valid
    · have out : ¬ block < (reachableMask graph roots).size := by simpa [inv.size] using valid
      simp [Array.getElem?_eq_none (Nat.le_of_not_lt out)] at mark
  · intro reached
    have closed {i : Nat} (h : ReachableFrom graph roots i) :
        i < graph.size ∧ Marked (reachableMask graph roots) i := by
      induction h with
      | root member valid =>
        exact ⟨valid, by simpa [Covered] using inv.rootsCovered _ member valid⟩
      | edge _ edge valid ih =>
        exact ⟨valid, by simpa [Covered] using inv.closed ih.2 edge valid⟩
    obtain ⟨valid, marked⟩ := closed reached
    exact (mark_iff valid).mpr marked

theorem mem_blockOrder {graph : Graph} {block : Nat} : block ∈ blockOrder graph ↔ Reachable graph block := by
  simp only [blockOrder, List.mem_filter, List.mem_range, mem_reachableMask]
  constructor
  · intro h
    exact reachableFrom_entry_iff.mp h.2
  · intro h
    have bound : block < graph.size := by cases h <;> assumption
    exact ⟨bound, reachableFrom_entry_iff.mpr h⟩

theorem blockOrder_sorted (graph : Graph) : (blockOrder graph).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

theorem blockOrder_nodup (graph : Graph) : (blockOrder graph).Nodup :=
  (blockOrder_sorted graph).imp Nat.ne_of_lt

theorem blockOrder_empty : blockOrder #[] = [] := rfl

end ParserProofs.CoroutineReachability

end

section
namespace ParserProofs

inductive ExceptionRoute where
  | copyIntoThrownSlot
  | exitContinuationAndRethrow
  deriving DecidableEq, Repr

inductive SlotSource where
  | none
  | plan
  | override
  deriving DecidableEq, Repr

structure ResumeInput where
  isFirstBlock : Bool
  hasTransition : Bool
  hasThrownResultSlot : Bool
  isMutexAcquisition : Bool
  hasOverrideSlot : Bool
  hasPlanSlot : Bool
  deriving DecidableEq, Repr

def needsDispatcherEntry (input : ResumeInput) : Bool :=
  input.isFirstBlock || input.hasTransition

def exceptionRoute (input : ResumeInput) : ExceptionRoute :=
  if input.hasThrownResultSlot then
    .copyIntoThrownSlot
  else
    .exitContinuationAndRethrow

def skipCancellationCheck (input : ResumeInput) : Bool :=
  input.isMutexAcquisition

def slotSource (input : ResumeInput) : SlotSource :=
  if input.hasOverrideSlot then
    .override
  else if input.hasPlanSlot then
    .plan
  else
    .none

def encodeInput (input : ResumeInput) : UInt64 :=
  (if input.isFirstBlock then 1 else 0) +
  (if input.hasTransition then 2 else 0) +
  (if input.hasThrownResultSlot then 4 else 0) +
  (if input.isMutexAcquisition then 8 else 0) +
  (if input.hasOverrideSlot then 16 else 0) +
  (if input.hasPlanSlot then 32 else 0)

def decodeInput (flags : UInt64) : ResumeInput := {
  isFirstBlock := flags &&& 1 != 0
  hasTransition := flags &&& 2 != 0
  hasThrownResultSlot := flags &&& 4 != 0
  isMutexAcquisition := flags &&& 8 != 0
  hasOverrideSlot := flags &&& 16 != 0
  hasPlanSlot := flags &&& 32 != 0
}

def encodeRoute : ExceptionRoute → UInt64
  | .copyIntoThrownSlot => 0
  | .exitContinuationAndRethrow => 1

def encodeSlotSource : SlotSource → UInt64
  | .none => 0
  | .plan => 1
  | .override => 2

def encodeDecision (input : ResumeInput) : UInt64 :=
  (if needsDispatcherEntry input then 1 else 0) +
  encodeRoute (exceptionRoute input) * 2 +
  (if skipCancellationCheck input then 4 else 0) +
  encodeSlotSource (slotSource input) * 8

theorem first_block_always_needs_dispatcher_entry (input : ResumeInput)
    (h : input.isFirstBlock = true) :
    needsDispatcherEntry input = true := by
  simp [needsDispatcherEntry, h]

theorem transition_block_needs_dispatcher_entry (input : ResumeInput)
    (h : input.hasTransition = true) :
    needsDispatcherEntry input = true := by
  simp [needsDispatcherEntry, h]

theorem ordinary_block_has_no_dispatcher_entry (input : ResumeInput)
    (hfirst : input.isFirstBlock = false) (htrans : input.hasTransition = false) :
    needsDispatcherEntry input = false := by
  simp [needsDispatcherEntry, hfirst, htrans]

theorem thrown_slot_routes_exception_into_slot (input : ResumeInput)
    (h : input.hasThrownResultSlot = true) :
    exceptionRoute input = .copyIntoThrownSlot := by
  simp [exceptionRoute, h]

theorem no_thrown_slot_exits_and_rethrows (input : ResumeInput)
    (h : input.hasThrownResultSlot = false) :
    exceptionRoute input = .exitContinuationAndRethrow := by
  simp [exceptionRoute, h]

theorem mutex_acquisition_skips_cancellation (input : ResumeInput)
    (h : input.isMutexAcquisition = true) :
    skipCancellationCheck input = true := by
  simp [skipCancellationCheck, h]

theorem non_mutex_checks_cancellation (input : ResumeInput)
    (h : input.isMutexAcquisition = false) :
    skipCancellationCheck input = false := by
  simp [skipCancellationCheck, h]

theorem override_slot_wins_over_plan (input : ResumeInput)
    (h : input.hasOverrideSlot = true) :
    slotSource input = .override := by
  simp [slotSource, h]

theorem plan_slot_used_without_override (input : ResumeInput)
    (ho : input.hasOverrideSlot = false) (hp : input.hasPlanSlot = true) :
    slotSource input = .plan := by
  simp [slotSource, ho, hp]

theorem no_slot_without_override_or_plan (input : ResumeInput)
    (ho : input.hasOverrideSlot = false) (hp : input.hasPlanSlot = false) :
    slotSource input = .none := by
  simp [slotSource, ho, hp]

theorem decode_encode_input_roundtrip (input : ResumeInput) :
    decodeInput (encodeInput input) = input := by
  cases input with
  | mk f t r m o p =>
    cases f <;> cases t <;> cases r <;> cases m <;> cases o <;> cases p <;>
      decide

end ParserProofs

end

section
-- KUU-4894: an abstract model of the coroutine state machine that
-- `CoroutineLoweringPass+StateMachine.swift` emits. The machine is a list of
-- states; each state emits its observable side effects exactly once when
-- entered and then either falls through, completes, throws, or suspends.
-- A resume re-enters execution AFTER the suspension state, so the effects of
-- every state before the suspension point are observed exactly once — the
-- proof examples pin this down for symbolic effect counts.

namespace ParserProofs

/-- What a state does when control leaves it. -/
inductive SMStep where
  /-- Fall through to the next state. -/
  | advance
  /-- Suspend until a resume delivers a value. -/
  | suspendValue
  /-- Suspend until a resume delivers a value or rethrows an exception. -/
  | suspendOrThrow
  /-- Return normally. -/
  | complete
  /-- Throw, aborting the machine. -/
  | throwError

/-- One machine state: effects emitted on entry and its step. -/
structure SMState where
  effectsOnEntry : Nat
  step : SMStep

/-- The outcome of running the machine. -/
inductive SMOutcome where
  /-- Completed normally with the total observed effects. -/
  | completed (effects : Nat)
  /-- Aborted by an exception with the effects observed before the abort. -/
  | thrown (effects : Nat)
  /-- Suspended; the remaining states start at the suspension state itself,
      and `effects` have been observed so far. -/
  | suspended (remaining : List SMState) (effects : Nat)

/-- Run synchronously until completion, a throw, or the first suspension.
    Each state is entered at most once because the recursion consumes the
    state list. -/
def runSync : List SMState → Nat → SMOutcome
  | [], acc => .completed acc
  | s :: rest, acc =>
      let acc' := acc + s.effectsOnEntry
      match s.step with
      | .advance => runSync rest acc'
      | .suspendValue => .suspended (s :: rest) acc'
      | .suspendOrThrow => .suspended (s :: rest) acc'
      | .complete => .completed acc'
      | .throwError => .thrown acc'

/-- A resume event delivered to a suspended machine. -/
inductive Resume where
  | value
  | exception

/-- Resume a suspended machine. A value continues at the state AFTER the
    suspension point — the suspended state's own effects are not replayed.
    An exception delivered to a `suspendOrThrow` state rethrows immediately;
    delivered to a `suspendValue` state it also aborts (there is no value to
    continue with). -/
def resume (event : Resume) : List SMState → Nat → SMOutcome
  | s :: rest, acc =>
      match event, s.step with
      | .value, _ => runSync rest acc
      | .exception, _ => .thrown acc
  | [], acc => .thrown acc

-- ---------------------------------------------------------------------------
-- Proof example 1: synchronous completion. A machine that never suspends
-- completes with exactly the sum of its states' effects, each counted once.
-- ---------------------------------------------------------------------------

theorem sync_completion (a b : Nat) :
    runSync [⟨a, .advance⟩, ⟨b, .complete⟩] 0 = .completed (a + b) := by
  simp [runSync, Nat.add_comm]

-- ---------------------------------------------------------------------------
-- Proof example 2: two-stage suspend. With symbolic effect counts a b c,
-- the machine suspends twice and completes with a + b + c — every state's
-- effects observed exactly once across both resumes.
-- ---------------------------------------------------------------------------

theorem two_stage_suspend_first (a b c : Nat) :
    runSync [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] 0
      = .suspended [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] a := by
  simp [runSync]

theorem two_stage_suspend_second (a b c : Nat) :
    resume .value [⟨a, .suspendValue⟩, ⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] a
      = .suspended [⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] (a + b) := by
  simp [resume, runSync]

/-- The key no-replay property: after both resumes the total is a + b + c.
    Since a, b, c are arbitrary, each state's effects contribute exactly once;
    in particular the pre-suspension effects a (and b) are never re-observed. -/
theorem two_stage_suspend_completion (a b c : Nat) :
    resume .value [⟨b, .suspendOrThrow⟩, ⟨c, .complete⟩] (a + b)
      = .completed (a + b + c) := by
  simp [resume, runSync, Nat.add_assoc]

-- ---------------------------------------------------------------------------
-- Proof example 3: resume exception. An exception delivered to a suspended
-- machine aborts it with exactly the effects observed before the suspension
-- point — nothing is replayed and nothing after the suspension is observed.
-- ---------------------------------------------------------------------------

theorem resume_exception_aborts (a b : Nat) :
    resume .exception [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a = .thrown a := by
  simp [resume]

/-- Composing the run: machine suspends with `a` observed, then the exception
    resume yields `thrown a` — the final observation contains only the
    pre-suspension effects, once. -/
theorem resume_exception_end_to_end (a b : Nat) :
    runSync [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] 0
      = .suspended [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a
    ∧ resume .exception [⟨a, .suspendOrThrow⟩, ⟨b, .complete⟩] a = .thrown a := by
  exact ⟨by simp [runSync], by simp [resume]⟩

-- ---------------------------------------------------------------------------
-- General properties.
-- ---------------------------------------------------------------------------

/-- Effects accumulate monotonically within one synchronous pass: the
    accumulator never decreases, so no effects are ever un-observed. -/
theorem runSync_effects_monotone : ∀ (states : List SMState) (acc : Nat),
    (match runSync states acc with
     | .completed e => acc ≤ e
     | .thrown e => acc ≤ e
     | .suspended _ e => acc ≤ e) := by
  intro states
  induction states with
  | nil => intro acc; simp [runSync]
  | cons s rest ih =>
      intro acc
      simp only [runSync]
      cases s.step with
      | advance =>
          have h := ih (acc + s.effectsOnEntry)
          have le : acc ≤ acc + s.effectsOnEntry := Nat.le_add_right acc s.effectsOnEntry
          cases hr : runSync rest (acc + s.effectsOnEntry) with
          | completed e =>
              simp only [hr] at h
              exact Nat.le_trans le h
          | thrown e =>
              simp only [hr] at h
              exact Nat.le_trans le h
          | suspended rem e =>
              simp only [hr] at h
              exact Nat.le_trans le h
      | suspendValue => simp
      | suspendOrThrow => simp
      | complete => simp [Nat.le_add_right]
      | throwError => simp [Nat.le_add_right]

end ParserProofs

end

section
set_option warningAsError true

namespace ParserProofs.GCFrameExitPlan

-- A generated frame leaves through one runtime call (kk_gc_frame_exit) that
-- pops the shadow frame carrying its precise root slots and its logical
-- stack-trace entry, so root-frame leave, shadow pop and stack-trace exit are
-- a single event.
inductive FrameExitEvent where
  | frameExit
  | returnValue
  deriving BEq, DecidableEq, Repr

structure FrameExitPlan where
  rootFrameExitCount : Nat
  handoffPendingRoot : Bool
  events : List FrameExitEvent

def frameExitEvents : List FrameExitEvent :=
  [.frameExit, .returnValue]

def plan (rootFrameInstalled handoffReturn exceptional : Bool) : FrameExitPlan :=
  let _ := exceptional
  { rootFrameExitCount := if rootFrameInstalled then 1 else 0,
    handoffPendingRoot := handoffReturn,
    events := frameExitEvents }

theorem events_shape (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events = frameExitEvents := rfl

theorem single_frame_exit (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events.count .frameExit = 1 := rfl

theorem frame_exit_before_return (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).events.idxOf .frameExit <
      (plan rootFrameInstalled handoffReturn exceptional).events.idxOf .returnValue := by
  decide +revert

theorem root_frame_exit_count_matches_frame_presence (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).rootFrameExitCount =
      (if rootFrameInstalled then 1 else 0) := by
  cases rootFrameInstalled <;> rfl

theorem handoff_flag_is_input (rootFrameInstalled handoffReturn exceptional : Bool) :
    (plan rootFrameInstalled handoffReturn exceptional).handoffPendingRoot = handoffReturn := rfl

theorem exceptional_paths_share_events (rootFrameInstalled handoffReturn : Bool) :
    (plan rootFrameInstalled handoffReturn true).events =
      (plan rootFrameInstalled handoffReturn false).events := rfl

end ParserProofs.GCFrameExitPlan

end

section
set_option warningAsError true

namespace ParserProofs.GCRootClearance

def liveAt (live : Array Bool) (expression : Nat) : Bool :=
  live.getD expression false

def slotAt (slots : Array Nat) (rootCount expression : Nat) : Nat :=
  slots.getD expression rootCount

def isClearable (live : Array Bool) (slots : Array Nat) (rootCount expression : Nat) : Bool :=
  !liveAt live expression && slotAt slots rootCount expression < rootCount

def clearancePlan (candidates : List Nat) (live : Array Bool) (slots : Array Nat) (rootCount : Nat) : List Nat :=
  candidates.filter (fun expression => isClearable live slots rootCount expression)

theorem clearancePlan_subset_candidates (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    expression ∈ candidates := by
  exact (List.mem_filter.mp member).1

theorem clearancePlan_not_live (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    liveAt live expression = false := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  exact clearable.1

theorem clearancePlan_slot_in_bounds (candidates : List Nat) (live : Array Bool) (slots : Array Nat)
    (rootCount expression : Nat)
    (member : expression ∈ clearancePlan candidates live slots rootCount) :
    slotAt slots rootCount expression < rootCount := by
  have clearable := (List.mem_filter.mp member).2
  simp [isClearable] at clearable
  exact clearable.2

end ParserProofs.GCRootClearance

end

section
set_option warningAsError true

namespace ParserProofs.GCRootFramePlan

private def validFieldCount (kind count : Nat) : Bool :=
  match kind with
  | 0 | 1 | 2 | 3 | 4 | 18 | 22 | 24 | 25 | 26 | 27 => count == 0
  | 5 | 17 => count == 2
  | 6 | 14 | 15 | 16 | 19 | 21 | 23 => count == 1
  | 7 => count == 3
  | 8 | 9 | 13 => count == 2
  | 10 => true
  | 11 => count >= 1
  | 12 => count == 1
  | 20 => count <= 1
  | _ => false

structure ExpressionSet where
  ordered : Array UInt32 := #[]
  membership : Std.HashSet UInt32 := {}

def emptyExpressionSet : ExpressionSet := {}

def acceptsInstruction (kind : UInt32) (fieldCount : Nat) : Bool :=
  validFieldCount kind.toNat fieldCount

def addEligibleExpression (expressions : ExpressionSet) (field : UInt64) : ExpressionSet :=
  if (field &&& 0x8000000000000000) == 0 then expressions else
  let expressionID := field.toUInt32
  if expressions.membership.contains expressionID then expressions else
  { ordered := expressions.ordered.push expressionID,
    membership := expressions.membership.insert expressionID }

private def signedExpressionOrderKey (expressionID : UInt32) : Nat :=
  let bits := expressionID.toNat
  if bits < 2147483648 then bits + 2147483648 else bits - 2147483648

def sortedExpressions (expressions : ExpressionSet) : Array UInt32 :=
  expressions.ordered.qsort fun left right =>
    signedExpressionOrderKey left < signedExpressionOrderKey right

inductive PrimitiveNullability where
  | nonNull | nullable | platformType

inductive RootType where
  | unknown | error | unit | nullableUnit | platformUnit | nothing | any | stringStruct
  | primitive (nullability : PrimitiveNullability)
  | classType | typeParam | functionType | intersection | kClassType

inductive SymbolKind where
  | unknown | object | property | field | backingField | other

def isReferenceType : RootType → Bool
  | .unknown | .any | .classType | .typeParam | .functionType | .intersection | .kClassType => true
  | .primitive .nullable | .primitive .platformType => true
  | .error | .unit | .nullableUnit | .platformUnit | .nothing | .stringStruct | .primitive .nonNull => false

def isDeclaredGlobalRoot (isThreadLocal : Bool) (type : RootType) : Bool :=
  !isThreadLocal && isReferenceType type

def isUndeclaredGlobalRoot (isThreadLocal : Bool) (kind : SymbolKind) : Bool :=
  !isThreadLocal && (match kind with
    | .object | .property | .field | .backingField => isReferenceType .unknown
    | .unknown | .other => false)

theorem threadLocalGlobalsAreExcluded (type : RootType) (kind : SymbolKind) :
    isDeclaredGlobalRoot true type = false ∧ isUndeclaredGlobalRoot true kind = false := by
  exact ⟨rfl, rfl⟩

theorem declaredStaticGlobalUsesReferenceType (type : RootType) :
    isDeclaredGlobalRoot false type = isReferenceType type := by
  rfl

def parameterSlot (ordinal : Nat) : Nat :=
  ordinal

def expressionSlot (parameterCount ordinal : Nat) : Nat :=
  parameterCount + ordinal

def slotCount (parameterCount expressionCount : Nat) : Nat :=
  parameterCount + expressionCount

theorem parameterSlotInjective {left right : Nat}
    (same : parameterSlot left = parameterSlot right) : left = right := by
  simpa [parameterSlot] using same

theorem expressionSlotInjective {parameterCount left right : Nat}
    (same : expressionSlot parameterCount left = expressionSlot parameterCount right) :
    left = right := by
  unfold expressionSlot at same
  omega

theorem parameterSlotsPreserveOrder {left right : Nat}
    (before : left < right) : parameterSlot left < parameterSlot right := by
  simpa [parameterSlot] using before

theorem expressionSlotsPreserveOrder (parameterCount : Nat) {left right : Nat}
    (before : left < right) :
    expressionSlot parameterCount left < expressionSlot parameterCount right := by
  unfold expressionSlot
  omega

theorem parameterSlotPrecedesExpressionSlot {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal < expressionSlot parameterCount expressionOrdinal := by
  unfold parameterSlot expressionSlot
  omega

theorem parameterAndExpressionSlotsDisjoint {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal ≠ expressionSlot parameterCount expressionOrdinal := by
  have before := parameterSlotPrecedesExpressionSlot (parameterCount := parameterCount)
    (parameterOrdinal := parameterOrdinal) (expressionOrdinal := expressionOrdinal) isParameter
  omega

theorem slotCoverage {slot parameterCount expressionCount : Nat}
    (inside : slot < slotCount parameterCount expressionCount) :
    (slot < parameterCount ∧ parameterSlot slot = slot) ∨
      (slot - parameterCount < expressionCount ∧
        expressionSlot parameterCount (slot - parameterCount) = slot) := by
  unfold slotCount at inside
  unfold parameterSlot expressionSlot
  by_cases isParameter : slot < parameterCount
  · exact Or.inl ⟨isParameter, rfl⟩
  · right
    omega

end ParserProofs.GCRootFramePlan

end

section
set_option warningAsError true

namespace ParserProofs.SuspensionContexts

/-- Facts about one nested lambda boundary, in outer-to-inner source order.
`suppliesSuspension` is a suspend function type or a suspend lambda argument;
`inheritsInline` is an inline lambda argument that transparently propagates the
current state. -/
structure LambdaFacts where
  suppliesSuspension : Bool
  inheritsInline : Bool
deriving DecidableEq, Repr

/-- One left-to-right step of the suspension-context fold. A suspend lambda
enables suspension, a non-inline non-suspend lambda disables it, and an inline
non-suspend lambda preserves the incoming state. -/
def step (allowed : Bool) (lambda : LambdaFacts) : Bool :=
  if lambda.suppliesSuspension then
    true
  else if !lambda.inheritsInline then
    false
  else
    allowed

/-- The production decision: start with the enclosing function's suspend bit
and fold every nested lambda in outer-to-inner order. -/
def allowsSuspension (functionIsSuspend : Bool) (lambdas : List LambdaFacts) : Bool :=
  lambdas.foldl step functionIsSuspend

def transparent (lambda : LambdaFacts) : Bool :=
  !lambda.suppliesSuspension && lambda.inheritsInline

theorem no_lambdas_preserve_function_state (functionIsSuspend : Bool) :
    allowsSuspension functionIsSuspend [] = functionIsSuspend := by
  cases functionIsSuspend <;> rfl

theorem suspend_step_enables (allowed : Bool) (lambda : LambdaFacts)
    (supplies : lambda.suppliesSuspension = true) :
    step allowed lambda = true := by
  simp [step, supplies]

theorem blocking_step_disables (allowed : Bool) (lambda : LambdaFacts)
    (nonSuspend : lambda.suppliesSuspension = false)
    (nonInline : lambda.inheritsInline = false) :
    step allowed lambda = false := by
  simp [step, nonSuspend, nonInline]

theorem transparent_step_preserves (allowed : Bool) (lambda : LambdaFacts)
    (isTransparent : transparent lambda = true) :
    step allowed lambda = allowed := by
  cases supplies : lambda.suppliesSuspension <;> cases inline : lambda.inheritsInline <;>
    simp [transparent, step, supplies, inline] at isTransparent ⊢

theorem transparent_lambdas_preserve_function_state
    (functionIsSuspend : Bool) (lambdas : List LambdaFacts)
    (allTransparent : ∀ lambda, lambda ∈ lambdas → transparent lambda = true) :
    allowsSuspension functionIsSuspend lambdas = functionIsSuspend := by
  induction lambdas generalizing functionIsSuspend with
  | nil => exact no_lambdas_preserve_function_state functionIsSuspend
  | cons lambda rest ih =>
      have headTransparent := allTransparent lambda (by simp)
      have restTransparent : ∀ item, item ∈ rest → transparent item = true := by
        intro item membership
        exact allTransparent item (by simp [membership])
      rw [allowsSuspension, List.foldl_cons,
        transparent_step_preserves functionIsSuspend lambda headTransparent]
      exact ih (functionIsSuspend := functionIsSuspend) restTransparent

theorem later_suspend_overrides_earlier_boundary :
    allowsSuspension false [
      { suppliesSuspension := false, inheritsInline := false },
      { suppliesSuspension := true, inheritsInline := false }
    ] = true := by decide

theorem later_boundary_overrides_earlier_suspend :
    allowsSuspension true [
      { suppliesSuspension := true, inheritsInline := false },
      { suppliesSuspension := false, inheritsInline := false }
    ] = false := by decide

theorem inline_boundary_inherits_current_state :
    allowsSuspension true [
      { suppliesSuspension := false, inheritsInline := true }
    ] = true ∧
    allowsSuspension false [
      { suppliesSuspension := false, inheritsInline := true }
    ] = false := by decide

end ParserProofs.SuspensionContexts

end
