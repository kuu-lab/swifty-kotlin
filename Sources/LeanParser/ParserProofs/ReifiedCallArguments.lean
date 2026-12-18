namespace ParserProofs.ReifiedCallArguments

structure Intersection where
  partCount : Nat
  anyCount : Nat
  uncapturedParameterCount : Nat

structure Argument where
  containsCapture : Bool
  intersection : Option Intersection

structure Parameter where
  isReified : Bool
  argument : Option Argument

inductive Diagnostic where
  | capture
  | intersection
  deriving DecidableEq

def diagnose (isKotlinArrayOf : Bool) (index : Nat) (parameter : Parameter) : Option Diagnostic := do
  if !(parameter.isReified || (isKotlinArrayOf && index == 0)) then
    none
  else
    let argument ← parameter.argument
    if argument.containsCapture then
      some .capture
    else
      let parts ← argument.intersection
      if parts.partCount == 2 && parts.anyCount == 1 && parts.uncapturedParameterCount == 1 then
        none
      else
        some .intersection

def plan (isKotlinArrayOf : Bool) (parameters : List Parameter) : List (Option Diagnostic) :=
  parameters.zipIdx.map fun (parameter, index) => diagnose isKotlinArrayOf index parameter

theorem capture_first (isKotlinArrayOf : Bool) (index : Nat) (parts : Option Intersection) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨true, parts⟩⟩ = some .capture := by
  simp [diagnose]

theorem accepts_definitely_non_null (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, some ⟨false, some ⟨2, 1, 1⟩⟩⟩ = none := by
  rfl

theorem ignores_missing_argument (isKotlinArrayOf : Bool) (index : Nat) :
    diagnose isKotlinArrayOf index ⟨true, none⟩ = none := by
  simp [diagnose]

end ParserProofs.ReifiedCallArguments
