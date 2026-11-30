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
  · simp [Array.getD, hTarget, Array.getElem_set, hIndex]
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
        simp_all [stateBit, hInstruction, hValue]

theorem transferBit_mono (program : Program) {left right : State program}
    (hLeft : stateLe program left right) (instruction value : Nat)
    (hValue : value < program.variableCount)
    (hLive : transferBit program left.val instruction value = true) :
    transferBit program right.val instruction value = true := by
  unfold transferBit at hLive ⊢
  simp only [Bool.or_eq_true, Bool.and_eq_true, Bool.not_eq_true] at hLive ⊢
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
  ⟨emptyState program, by
    intro instruction hInstruction value hValue hLive
    simp [emptyState, emptyValues, stateBit, hInstruction, hValue] at hLive⟩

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
