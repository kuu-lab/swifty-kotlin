set_option warningAsError true

namespace ParserProofs.ImportedEnumEnsureInitPlan

inductive Choice where
  | importedEnsureInit (symbol : UInt32)
  | legacyCompanionInit (symbol : UInt32)
  | none
  deriving DecidableEq

def resolve (enumEnsureInit companionLazyInit : Option UInt32) : Choice :=
  match enumEnsureInit with
  | some symbol => .importedEnsureInit symbol
  | none =>
    match companionLazyInit with
    | some symbol => .legacyCompanionInit symbol
    | none => .none

theorem imported_enum_ensure_init_precedes_companion
    (enumInit companionInit : UInt32) :
    resolve (some enumInit) (some companionInit) = .importedEnsureInit enumInit := by
  rfl

theorem missing_enum_ensure_init_uses_legacy_companion
    (companionInit : UInt32) :
    resolve none (some companionInit) = .legacyCompanionInit companionInit := by
  rfl

theorem missing_initializers_keep_existing_path :
    resolve none none = .none := by
  rfl

end ParserProofs.ImportedEnumEnsureInitPlan
