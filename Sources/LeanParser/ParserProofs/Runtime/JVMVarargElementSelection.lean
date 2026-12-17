import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Runtime.JVMVarargElementSelection

open ParserProofs.JVMVarargElement

structure Input where
  hasBinding : Bool
  hasSignature : Bool
  varargIndexInBounds : Bool
  isVararg : Bool
  parameterTypeInBounds : Bool
  substitutionState : SubstitutionState

structure Result where
  action : ElementAction

-- @describe scalar
def run (input : Input) : Result :=
  let facts : SelectionFacts := {
    hasBinding := input.hasBinding
    hasSignature := input.hasSignature
    varargIndexInBounds := input.varargIndexInBounds
    isVararg := input.isVararg
    parameterTypeInBounds := input.parameterTypeInBounds
  }
  ⟨selectAction facts input.substitutionState⟩

end ParserProofs.Runtime.JVMVarargElementSelection
