set_option warningAsError true

namespace ParserProofs.EnumLazyInitTriggers

inductive Trigger where
  | entry (enumInit companionInit blockInit : Option UInt64)
  | companionCall (enumInit : Option UInt64)

def plan (function : UInt64) (isEnumInitializer : Bool) (trigger : Trigger) : List UInt64 :=
  if isEnumInitializer then []
  else
    match trigger with
    | .entry enumInit companionInit blockInit =>
      enumInit.toList ++ ((companionInit.orElse fun _ => blockInit).filter (· != function)).toList
    | .companionCall enumInit =>
      (enumInit.filter (· != function)).toList

theorem enum_initializer_excludes_all_triggers (function : UInt64) (trigger : Trigger) :
    plan function true trigger = [] := rfl

theorem entry_initializes_enum_before_explicit_companion
    (function enumInit companionInit : UInt64) (blockInit : Option UInt64)
    (different : companionInit ≠ function) :
    plan function false (.entry (some enumInit) (some companionInit) blockInit) =
      [enumInit, companionInit] := by
  simp [plan, Option.orElse, Option.filter, different]

theorem entry_falls_back_to_block
    (function blockInit : UInt64) (enumInit : Option UInt64) (different : blockInit ≠ function) :
    plan function false (.entry enumInit none (some blockInit)) = enumInit.toList ++ [blockInit] := by
  simp [plan, Option.orElse, Option.filter, different]

theorem entry_in_companion_excludes_that_companion
    (function : UInt64) (enumInit blockInit : Option UInt64) :
    plan function false (.entry enumInit (some function) blockInit) = enumInit.toList := by
  simp [plan, Option.orElse, Option.filter]

theorem direct_companion_call_initializes_its_enum (function enumInit : UInt64)
    (different : enumInit ≠ function) :
    plan function false (.companionCall (some enumInit)) = [enumInit] := by
  simp [plan, Option.filter, different]

end ParserProofs.EnumLazyInitTriggers
