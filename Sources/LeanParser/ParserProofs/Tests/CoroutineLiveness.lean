import Lean
import ParserProofs.CoroutineLiveness

set_option warningAsError true
set_option maxHeartbeats 1000000

namespace ParserProofs.Tests.CoroutineLiveness

open ParserProofs.CoroutineLiveness

def branchLoopCaptureProgram : Program := {
  instructionCount := 4
  variableCount := 3
  successors := #[#[1, 3], #[2], #[0, 3], #[]]
  uses := #[#[false, false, false], #[true, false, false], #[false, false, true], #[false, false, false]]
  defs := #[#[false, true, false], #[false, false, true], #[false, false, false], #[false, false, false]]
}

def rowWeight (row : Array Bool) : Nat → Nat
  | 0 => 0
  | size + 1 => rowWeight row size + if row.getD size false then 1 else 0

theorem rowWeight_bound (row : Array Bool) : ∀ size, rowWeight row size ≤ size := by
  intro size
  induction size with
  | zero => simp [rowWeight]
  | succ size ih =>
      have hBit : (if row.getD size false then 1 else 0) ≤ 1 := by
        cases hValue : row.getD size false <;> simp [hValue] <;> omega
      simp only [rowWeight]
      omega

theorem rowWeight_mono (left right : Array Bool) : ∀ size,
    (∀ value, value < size → left.getD value false = true → right.getD value false = true) →
      rowWeight left size ≤ rowWeight right size := by
  intro size
  induction size with
  | zero => intro _; simp [rowWeight]
  | succ size ih =>
      intro hLe
      have hPrefix := ih (by
        intro value hValue hLeft
        exact hLe value (by omega) hLeft)
      have hCurrent := hLe size (by omega)
      cases hLeft : left.getD size false <;> cases hRight : right.getD size false <;>
        simp_all [rowWeight] <;> omega

theorem rowWeight_strict (left right : Array Bool) : ∀ size,
    (∀ value, value < size → left.getD value false = true → right.getD value false = true) →
    (∃ value, value < size ∧ left.getD value false = false ∧ right.getD value false = true) →
      rowWeight left size < rowWeight right size := by
  intro size
  induction size with
  | zero => intro _ witness; rcases witness with ⟨_, h, _, _⟩; omega
  | succ size ih =>
      intro hLe witness
      obtain ⟨value, hValue, hLeftValue, hRightValue⟩ := witness
      have hPrefixLe := rowWeight_mono left right size (by
        intro index hIndex hLeft
        exact hLe index (by omega) hLeft)
      by_cases hLast : value = size
      · subst value
        simp [rowWeight, hLeftValue, hRightValue]
        omega
      · have hPrefixValue : value < size := by omega
        have hPrefixStrict := ih (by
          intro index hIndex hLeft
          exact hLe index (by omega) hLeft) ⟨value, hPrefixValue, hLeftValue, hRightValue⟩
        have hCurrentLe := hLe size (by omega)
        cases hLeft : left.getD size false <;> cases hRight : right.getD size false <;>
          simp_all [rowWeight] <;> omega

def stateWeight (state : Array (Array Bool)) : Nat → Nat → Nat
  | 0, _ => 0
  | count + 1, values => stateWeight state count values + rowWeight (state.getD count #[]) values

theorem stateWeight_bound (state : Array (Array Bool)) : ∀ count values,
    stateWeight state count values ≤ count * values := by
  intro count
  induction count with
  | zero => intro values; simp [stateWeight]
  | succ count ih =>
      intro values
      have hPrefix := ih values
      have hRow := rowWeight_bound (state.getD count #[]) values
      calc
        stateWeight state (count + 1) values =
            stateWeight state count values + rowWeight (state.getD count #[]) values := rfl
        _ ≤ count * values + values := Nat.add_le_add hPrefix hRow
        _ = (count + 1) * values := by rw [Nat.succ_mul]

theorem stateWeight_mono_aux (left right : Array (Array Bool)) : ∀ count values,
    (∀ instruction, instruction < count →
      ∀ value, value < values → stateBit left instruction value = true →
        stateBit right instruction value = true) →
    stateWeight left count values ≤ stateWeight right count values := by
  intro count
  induction count with
  | zero => intro values _; simp [stateWeight]
  | succ count ih =>
      intro values hLe
      have hPrefix := ih values (by
        intro instruction hInstruction value hValue hLive
        exact hLe instruction (by omega) value hValue hLive)
      have hRow := rowWeight_mono (left.getD count #[]) (right.getD count #[]) values (by
        intro value hValue hLive
        exact hLe count (by omega) value hValue hLive)
      simp only [stateWeight]
      exact Nat.add_le_add hPrefix hRow

theorem stateWeight_mono (program : Program) {left right : State program}
    (hLe : stateLe program left right) :
    stateWeight left.val program.instructionCount program.variableCount ≤
      stateWeight right.val program.instructionCount program.variableCount :=
  stateWeight_mono_aux left.val right.val program.instructionCount program.variableCount
    (fun instruction hInstruction value hValue hLive =>
      hLe instruction hInstruction value hValue hLive)

theorem stateWeight_strict_aux (left right : Array (Array Bool)) : ∀ count values,
    (∀ instruction, instruction < count →
      ∀ value, value < values → stateBit left instruction value = true →
        stateBit right instruction value = true) →
    (∃ instruction, instruction < count ∧
      ∃ value, value < values ∧ stateBit left instruction value = false ∧
        stateBit right instruction value = true) →
    stateWeight left count values < stateWeight right count values := by
  intro count
  induction count with
  | zero => intro values _ witness; rcases witness with ⟨_, h, _, _, _, _⟩; omega
  | succ count ih =>
      intro values hLe witness
      obtain ⟨instruction, hInstruction, value, hValue, hLeftValue, hRightValue⟩ := witness
      have hPrefixLe := stateWeight_mono_aux left right count values (by
        intro index hIndex valueIndex hValueIndex hLive
        exact hLe index (by omega) valueIndex hValueIndex hLive)
      have hRowLe := rowWeight_mono (left.getD count #[]) (right.getD count #[]) values (by
        intro valueIndex hValueIndex hLive
        exact hLe count (by omega) valueIndex hValueIndex hLive)
      by_cases hLast : instruction = count
      · subst instruction
        have hRowStrict := rowWeight_strict (left.getD count #[]) (right.getD count #[]) values (by
          intro valueIndex hValueIndex hLive
          exact hLe count (by omega) valueIndex hValueIndex hLive)
          ⟨value, hValue, by simpa [stateBit] using hLeftValue,
            by simpa [stateBit] using hRightValue⟩
        simp only [stateWeight]
        omega
      · have hPrefixInstruction : instruction < count := by omega
        have hPrefixStrict := ih values (by
          intro index hIndex valueIndex hValueIndex hLive
          exact hLe index (by omega) valueIndex hValueIndex hLive)
          ⟨instruction, hPrefixInstruction, value, hValue, hLeftValue, hRightValue⟩
        simp only [stateWeight]
        omega

theorem stateWeight_strict (program : Program) {left right : State program}
    (hLe : stateLe program left right)
    (witness : ∃ instruction, instruction < program.instructionCount ∧
      ∃ value, value < program.variableCount ∧
        stateBit left.val instruction value = false ∧ stateBit right.val instruction value = true) :
    stateWeight left.val program.instructionCount program.variableCount <
      stateWeight right.val program.instructionCount program.variableCount :=
  stateWeight_strict_aux left.val right.val program.instructionCount program.variableCount
    (fun instruction hInstruction value hValue hLive =>
      hLe instruction hInstruction value hValue hLive) witness
namespace LivenessProof

structure OrderedFinite (α : Type) [DecidableEq α] where
  le : α → α → Prop
  rank : α → Nat
  bound : Nat
  le_refl : ∀ state, le state state
  le_trans : ∀ {first second third}, le first second → le second third → le first third
  rank_le : ∀ state, rank state ≤ bound
  rank_strict : ∀ {first second}, le first second → first ≠ second → rank first < rank second
theorem run_eq_of_fixed {α : Type} [DecidableEq α] (step : α → α) :
    ∀ fuel state, step state = state → ParserProofs.CoroutineLiveness.FiniteFixpoint.run step fuel state = state := by
  intro fuel
  induction fuel with
  | zero => intro state h; rfl
  | succ fuel ih =>
      intro state h
      simp [ParserProofs.CoroutineLiveness.FiniteFixpoint.run, h]

theorem run_stable {α : Type} [DecidableEq α] (order : OrderedFinite α) (step : α → α)
    (inflationary : ∀ state, order.le state (step state)) :
    ∀ fuel state, order.bound - order.rank state < fuel →
      step (ParserProofs.CoroutineLiveness.FiniteFixpoint.run step fuel state) =
        ParserProofs.CoroutineLiveness.FiniteFixpoint.run step fuel state := by
  intro fuel
  induction fuel with
  | zero =>
      intro state h
      omega
  | succ fuel ih =>
      intro state h
      by_cases hFixed : step state = state
      · simp [ParserProofs.CoroutineLiveness.FiniteFixpoint.run, hFixed]
      · have hRank := order.rank_strict (inflationary state) (fun equal => hFixed equal.symm)
        have hBound := order.rank_le (step state)
        have hFuel : order.bound - order.rank (step state) < fuel := by omega
        simpa [ParserProofs.CoroutineLiveness.FiniteFixpoint.run, hFixed] using ih (step state) hFuel

theorem run_stable_bound {α : Type} [DecidableEq α] (order : OrderedFinite α) (step : α → α)
    (inflationary : ∀ state, order.le state (step state)) (state : α) :
    step (ParserProofs.CoroutineLiveness.FiniteFixpoint.run step (order.bound + 1) state) =
      ParserProofs.CoroutineLiveness.FiniteFixpoint.run step (order.bound + 1) state := by
  apply run_stable order step inflationary
  have hRank := order.rank_le state
  omega

theorem run_below_fixed {α : Type} [DecidableEq α] (order : OrderedFinite α) (step : α → α)
    (monotone : ∀ {first second}, order.le first second → order.le (step first) (step second)) :
    ∀ fuel state fixed, order.le state fixed → step fixed = fixed →
      order.le (ParserProofs.CoroutineLiveness.FiniteFixpoint.run step fuel state) fixed := by
  intro fuel
  induction fuel with
  | zero =>
      intro state fixed hBelow _
      exact hBelow
  | succ fuel ih =>
      intro state fixed hBelow hFixed
      by_cases hStable : step state = state
      · simpa [ParserProofs.CoroutineLiveness.FiniteFixpoint.run, hStable] using hBelow
      · have hNext : order.le (step state) fixed := by
          have h := monotone hBelow
          simpa [hFixed] using h
        simpa [ParserProofs.CoroutineLiveness.FiniteFixpoint.run, hStable] using ih (step state) fixed hNext hFixed

end LivenessProof

def orderedFinite (program : Program) : LivenessProof.OrderedFinite (ProgressState program) where
  le := fun left right => stateLe program left.val right.val
  rank := fun state => stateWeight state.val.val program.instructionCount program.variableCount
  bound := program.instructionCount * program.variableCount
  le_refl := fun state => stateLe_refl program state.val
  le_trans := by
    intro first second third hFirstSecond hSecondThird
    exact stateLe_trans program hFirstSecond hSecondThird
  rank_le := by
    intro state
    exact stateWeight_bound state.val.val program.instructionCount program.variableCount
  rank_strict := by
    intro left right hLe hNe
    have hStateNe : left.val ≠ right.val := by
      intro hEq
      apply hNe
      exact Subtype.ext hEq
    have hWitness : ∃ instruction, instruction < program.instructionCount ∧
        ∃ value, value < program.variableCount ∧
          stateBit left.val.val instruction value = false ∧
          stateBit right.val.val instruction value = true := by
      by_cases hExists : ∃ instruction, instruction < program.instructionCount ∧
          ∃ value, value < program.variableCount ∧
            stateBit left.val.val instruction value = false ∧
            stateBit right.val.val instruction value = true
      · exact hExists
      · have hReverse : stateLe program right.val left.val := by
          intro instruction hInstruction value hValue hRightLive
          cases hLeftLive : stateBit left.val.val instruction value with
          | false => exact False.elim (hExists ⟨instruction, hInstruction, value, hValue, hLeftLive, hRightLive⟩)
          | true => rfl
        exact False.elim (hStateNe (stateLe_antisymm program hLe hReverse))
    exact stateWeight_strict program hLe hWitness
theorem fixedProgress_isFixed (program : Program) :
    advance program (fixedProgress program) = fixedProgress program := by
  exact LivenessProof.run_stable_bound (orderedFinite program) (advance program)
    (fun state => state.property) (initialProgressState program)

theorem fixedProgress_least (program : Program) (candidate : State program)
    (candidateFixed : stepState program candidate = candidate) :
    stateLe program (fixedProgress program).val candidate := by
  let candidateProgress : ProgressState program := ⟨candidate, by
    simpa [candidateFixed] using stateLe_refl program candidate⟩
  have hStart : stateLe program (initialProgressState program).val candidateProgress.val :=
    stateLe_empty program candidate
  have hStepFixed : advance program candidateProgress = candidateProgress := by
    apply Subtype.ext
    simp [advance, candidateProgress, candidateFixed]
  have hLeast := LivenessProof.run_below_fixed (orderedFinite program) (advance program)
    (fun {left right} h => stepState_mono program h)
    (iterationBound program) (initialProgressState program) candidateProgress hStart hStepFixed
  exact hLeast

#eval stateBit (liveOutState branchLoopCaptureProgram (solve branchLoopCaptureProgram)) 1 2
#eval stateBit (liveOutState branchLoopCaptureProgram (solve branchLoopCaptureProgram)) 1 1
#eval stateBit (liveOutState branchLoopCaptureProgram (solve branchLoopCaptureProgram)) 2 0

theorem captureUsedAfterSuspendIsLiveOut :
    stateBit (liveOutState branchLoopCaptureProgram (solve branchLoopCaptureProgram)) 1 2 = true := by
  decide

theorem killedValueIsNotLiveBeforeBranch :
    stateBit (solve branchLoopCaptureProgram) 0 1 = false := by
  decide

theorem loopValueReachesBackedge :
    stateBit (liveOutState branchLoopCaptureProgram (solve branchLoopCaptureProgram)) 2 0 = true := by
  decide

theorem branchLoopCaptureSolverIsFixed :
    stepState branchLoopCaptureProgram (fixedProgress branchLoopCaptureProgram).val =
      (fixedProgress branchLoopCaptureProgram).val := by
  exact congrArg Subtype.val (fixedProgress_isFixed branchLoopCaptureProgram)

theorem branchLoopCaptureSolverIsLeast (candidate : State branchLoopCaptureProgram)
    (candidateFixed : stepState branchLoopCaptureProgram candidate = candidate) :
    stateLe branchLoopCaptureProgram (fixedProgress branchLoopCaptureProgram).val candidate := by
  exact fixedProgress_least branchLoopCaptureProgram candidate candidateFixed

end ParserProofs.Tests.CoroutineLiveness
