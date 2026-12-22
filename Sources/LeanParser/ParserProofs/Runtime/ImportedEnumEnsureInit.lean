import ParserProofs.EnumEntryOverrideToStorage

namespace ParserProofs.Runtime.ImportedEnumEnsureInit

open ParserProofs.ImportedEnumEnsureInitPlan

inductive Route where
  | none
  | importedEnsureInit
  | legacyCompanionInit
  deriving DecidableEq

structure Input where
  enumEnsureInit : Option UInt32
  companionLazyInit : Option UInt32

structure Result where
  route : Route
  symbol : UInt32

-- @describe scalar
def run (input : Input) : Result :=
  match resolve input.enumEnsureInit input.companionLazyInit with
  | .importedEnsureInit symbol => ⟨.importedEnsureInit, symbol⟩
  | .legacyCompanionInit symbol => ⟨.legacyCompanionInit, symbol⟩
  | .none => ⟨.none, 0⟩

end ParserProofs.Runtime.ImportedEnumEnsureInit
