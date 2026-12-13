import ParserProofs.JVMVarargElement

namespace ParserProofs.Runtime.JVMVarargElementSelection

open ParserProofs.JVMVarargElement

structure Input where
  hasBinding : UInt8
  hasSignature : UInt8
  varargIndexInBounds : UInt8
  isVararg : UInt8
  parameterTypeInBounds : UInt8
  substitutionState : UInt8

structure Result where
  action : UInt8

private def decodeSubstitution : UInt8 → SubstitutionState
  | 0 => .unchanged
  | 1 => .changed
  | _ => .unknown

private def actionCode : ElementAction → UInt8
  | .erased => 0
  | .specialized => 1
  | .needsSubstitution => 2

-- @describe scalar
def run (input : Input) : Result :=
  let facts : SelectionFacts := {
    hasBinding := input.hasBinding != 0
    hasSignature := input.hasSignature != 0
    varargIndexInBounds := input.varargIndexInBounds != 0
    isVararg := input.isVararg != 0
    parameterTypeInBounds := input.parameterTypeInBounds != 0
  }
  ⟨actionCode (selectAction facts (decodeSubstitution input.substitutionState))⟩

end ParserProofs.Runtime.JVMVarargElementSelection
