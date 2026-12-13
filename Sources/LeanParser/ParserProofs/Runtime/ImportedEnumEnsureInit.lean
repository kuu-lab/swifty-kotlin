import ParserProofs.ImportedEnumEnsureInitPlan

namespace ParserProofs.Runtime.ImportedEnumEnsureInit

open ParserProofs.ImportedEnumEnsureInitPlan

structure Input where
  enumEnsureInit : UInt32
  companionLazyInit : UInt32

structure Result where
  route : UInt8
  symbol : UInt32

private def absentSymbol : UInt32 := UInt32.ofNat 4294967295

private def optionalSymbol (symbol : UInt32) : Option UInt32 :=
  if symbol == absentSymbol then none else some symbol

-- @describe scalar
def run (input : Input) : Result :=
  match resolve (optionalSymbol input.enumEnsureInit) (optionalSymbol input.companionLazyInit) with
  | .importedEnsureInit symbol => ⟨1, symbol⟩
  | .legacyCompanionInit symbol => ⟨2, symbol⟩
  | .none => ⟨0, 0⟩

end ParserProofs.Runtime.ImportedEnumEnsureInit
