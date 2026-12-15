import ParserProofs.Runtime.EnumLazyInitGuard

namespace ParserProofs.Runtime.EnumLazyInitGuardDecision

open ParserProofs.Runtime.EnumLazyInitGuard

structure Input where
  enumEnsureInit : Option UInt32
  localCompanionInit : Option UInt32
  importedCompanionInit : Option UInt32
  entryMarker : Option UInt32

structure Result where
  route : UInt8
  symbol : UInt32

-- @describe scalar
def run (input : Input) : Result :=
  let candidates : Candidates := {
    enumEnsureInit := input.enumEnsureInit
    localCompanionInit := input.localCompanionInit
    importedCompanionInit := input.importedCompanionInit
    entryMarker := input.entryMarker
  }
  let choice := select candidates
  ⟨choice.route, choice.symbol⟩

end ParserProofs.Runtime.EnumLazyInitGuardDecision
