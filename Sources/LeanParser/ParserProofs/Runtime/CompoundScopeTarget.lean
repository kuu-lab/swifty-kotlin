import ParserProofs.CompoundAssignmentScope

namespace ParserProofs.Runtime.CompoundScopeTarget

open ParserProofs.CompoundAssignmentScope

structure Input where
  hasImplicit : UInt8
  hasProperty : UInt8
  hasSingleton : UInt8
  dslBlocked : UInt8
  backingField : UInt8

structure Result where
  chosenTarget : UInt8
  diagnostic : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let chosen := match target (input.hasImplicit != 0) (input.hasProperty != 0) (input.hasSingleton != 0) with
    | .none => 0
    | .implicitProperty => 1
    | .lexicalProperty => 2
    | .singleton => 3
  let diagnostic := match missingDiagnostic (input.dslBlocked != 0) (input.backingField != 0) with
    | .unresolved => 0
    | .dslMarker => 1
    | .backingField => 2
  ⟨chosen, diagnostic⟩

end ParserProofs.Runtime.CompoundScopeTarget
