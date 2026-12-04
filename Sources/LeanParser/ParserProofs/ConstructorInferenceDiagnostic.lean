set_option warningAsError true

namespace ParserProofs.ConstructorInferenceDiagnostic

structure ParameterFacts where
  selfSubstitution : Bool
  capturedEnclosing : Bool
  activeBuilderInference : Bool
  lexical : Bool

structure Evidence where
  expectedType : Bool
  explicitType : Bool
  argument : Bool

def needsDiagnostic (facts : ParameterFacts) (evidence : Unit → Evidence) : Bool :=
  if !facts.selfSubstitution || facts.capturedEnclosing || facts.activeBuilderInference then
    false
  else if facts.lexical then
    let sources := evidence ()
    !(sources.expectedType || sources.explicitType || sources.argument)
  else
    true

def firstDiagnostic (facts : Nat → ParameterFacts) (evidence : Nat → Evidence)
    (index : Nat) : Nat → Option Nat
  | 0 => none
  | count + 1 =>
    if needsDiagnostic (facts index) (fun _ => evidence index) then some index
    else firstDiagnostic facts evidence (index + 1) count

theorem firstDiagnostic_some_iff (facts : Nat → ParameterFacts) (evidence : Nat → Evidence)
    (count start selected : Nat) :
    firstDiagnostic facts evidence start count = some selected ↔
      start ≤ selected ∧ selected < start + count ∧
      needsDiagnostic (facts selected) (fun _ => evidence selected) = true ∧
      (∀ prior, start ≤ prior → prior < selected →
        needsDiagnostic (facts prior) (fun _ => evidence prior) = false) := by
  induction count generalizing start with
  | zero =>
    constructor
    · simp [firstDiagnostic]
    · rintro ⟨lower, upper, _, _⟩
      omega
  | succ count ih =>
    unfold firstDiagnostic
    split
    next diagnostic =>
      constructor
      · intro found
        cases found
        exact ⟨Nat.le_refl _, by omega, diagnostic, by omega⟩
      · rintro ⟨lower, _, _, earlier⟩
        have equal : start = selected := by
          by_cases equal : start = selected
          · exact equal
          · have rejected := earlier start (Nat.le_refl _) (by omega)
            simp [diagnostic] at rejected
        rw [equal]
    next notDiagnostic =>
      have accepted : needsDiagnostic (facts start) (fun _ => evidence start) = false := by
        simpa using notDiagnostic
      rw [ih]
      constructor
      · rintro ⟨lower, upper, diagnostic, earlier⟩
        refine ⟨by omega, by omega, diagnostic, ?_⟩
        intro prior lowerPrior upperPrior
        by_cases equal : prior = start
        · simpa [equal] using accepted
        · exact earlier prior (by omega) upperPrior
      · rintro ⟨lower, upper, diagnostic, earlier⟩
        have different : selected ≠ start := by
          intro equal
          exact notDiagnostic (equal ▸ diagnostic)
        exact ⟨by omega, by omega, diagnostic, fun prior lowerPrior upperPrior =>
          earlier prior (by omega) upperPrior⟩

end ParserProofs.ConstructorInferenceDiagnostic
