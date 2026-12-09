set_option warningAsError true

namespace ParserProofs.KlibExternalConstructor

inductive ArgumentStorage where
  | current
  | pre240
  | regular
  deriving DecidableEq

def argumentStorage (hasCurrent hasPre240 : Bool) : ArgumentStorage :=
  if hasCurrent then .current else if hasPre240 then .pre240 else .regular

inductive Compatibility where
  | unknown
  | subtype
  | mismatch
  deriving DecidableEq

def applicable (argumentCount : Nat) (parameterCount : Option Nat)
    (compatibility : Nat → Compatibility) : Bool :=
  parameterCount == some argumentCount &&
    (List.range argumentCount).all fun index => compatibility index != .mismatch

def selectUnique (candidateCount : Nat) (isApplicable : Nat → Bool) : Option Nat :=
  match (List.range candidateCount).filter isApplicable with
  | [index] => some index
  | _ => none

theorem current_precedes_pre240 (hasPre240 : Bool) :
    argumentStorage true hasPre240 = .current := rfl

theorem pre240_precedes_regular : argumentStorage false true = .pre240 := rfl

theorem regular_when_others_empty : argumentStorage false false = .regular := rfl

theorem applicable_iff (argumentCount : Nat) (parameterCount : Option Nat)
    (compatibility : Nat → Compatibility) :
    applicable argumentCount parameterCount compatibility = true ↔
      parameterCount = some argumentCount ∧
        ∀ index < argumentCount, compatibility index ≠ .mismatch := by
  simp [applicable, List.all_eq_true]

theorem selectUnique_iff (candidateCount index : Nat) (isApplicable : Nat → Bool) :
    selectUnique candidateCount isApplicable = some index ↔
      (List.range candidateCount).filter isApplicable = [index] := by
  unfold selectUnique
  cases (List.range candidateCount).filter isApplicable with
  | nil => simp
  | cons first rest => cases rest <;> simp

end ParserProofs.KlibExternalConstructor
