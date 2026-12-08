import ParserProofs.JVMRepeatableAnnotations

namespace ParserProofs.Runtime.RepeatableContainerDecision

structure Input where
  hasContainer : UInt8
  hasExplicitContainer : UInt8

structure Result where
  decision : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match JVMRepeatableAnnotations.decideContainer (input.hasContainer == 1) (input.hasExplicitContainer == 1) with
  | .missingContainer => ⟨0⟩
  | .explicitContainerConflict => ⟨1⟩
  | .useContainer => ⟨2⟩

end ParserProofs.Runtime.RepeatableContainerDecision
