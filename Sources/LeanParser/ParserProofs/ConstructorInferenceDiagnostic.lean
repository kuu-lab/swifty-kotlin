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
  induction count generalizing start <;> grind [firstDiagnostic]

end ParserProofs.ConstructorInferenceDiagnostic
