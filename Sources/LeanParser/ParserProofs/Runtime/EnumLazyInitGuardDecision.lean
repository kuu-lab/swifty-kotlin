import ParserProofs.Runtime.EnumLazyInitGuard

namespace ParserProofs.Runtime.EnumLazyInitGuardDecision

open ParserProofs.Runtime.EnumLazyInitGuard

structure Input where
  enumEnsureInit : UInt32
  localCompanionInit : UInt32
  importedCompanionInit : UInt32
  entryMarker : UInt32

structure Result where
  route : UInt8
  symbol : UInt32

private def absentSymbol : UInt32 := UInt32.ofNat 4294967295

private def optionalSymbol (symbol : UInt32) : Option UInt32 :=
  if symbol == absentSymbol then none else some symbol

-- @describe scalar
def run (input : Input) : Result :=
  let candidates : Candidates := {
    enumEnsureInit := optionalSymbol input.enumEnsureInit
    localCompanionInit := optionalSymbol input.localCompanionInit
    importedCompanionInit := optionalSymbol input.importedCompanionInit
    entryMarker := optionalSymbol input.entryMarker
  }
  let choice := select candidates
  ⟨choice.route, choice.symbol⟩

end ParserProofs.Runtime.EnumLazyInitGuardDecision
