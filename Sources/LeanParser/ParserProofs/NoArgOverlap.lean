set_option warningAsError true

namespace ParserProofs.NoArgOverlap

structure ConstructorInput where
  parameterCount : Nat
  defaultFlags : List Bool
  isPrimary : Bool
  deriving Repr

def boolAt (flags : List Bool) (index : Nat) : Bool :=
  match flags[index]? with
  | some true => true
  | _ => false

def allParametersDefaulted (parameterCount : Nat) (flags : List Bool) : Bool :=
  (List.range parameterCount).all fun index => boolAt flags index

def shouldSkip (ctors : List ConstructorInput) : Bool :=
  ctors.any (fun ctor => ctor.parameterCount == 0) ||
  ctors.any (fun ctor => ctor.isPrimary && allParametersDefaulted ctor.parameterCount ctor.defaultFlags)

theorem zero_arg_and_all_default_primary_skip_instance :
    shouldSkip [⟨0, [], false⟩] ∧
    shouldSkip [⟨2, [true, true], true⟩] := by native_decide

theorem secondary_or_missing_defaults_do_not_skip_instance :
    !shouldSkip [⟨2, [true, true], false⟩] ∧
    !shouldSkip [⟨3, [true, true], true⟩] ∧
    !shouldSkip [⟨1, [], true⟩] := by native_decide

theorem mixed_constructors_use_any_match_instance :
    shouldSkip [⟨2, [true, false], true⟩, ⟨0, [], false⟩] ∧
    !shouldSkip [⟨2, [true, false], true⟩, ⟨1, [false], false⟩] := by native_decide

end ParserProofs.NoArgOverlap
