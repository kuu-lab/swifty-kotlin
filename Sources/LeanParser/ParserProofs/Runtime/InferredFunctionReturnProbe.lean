import ParserProofs.InferredFunctionReturns

namespace ParserProofs.Runtime.InferredFunctionReturnProbe

open ParserProofs.InferredFunctionReturns

structure Input where
  hasError : UInt8
  hasRecursiveError : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match chooseProbe {
    hasError := input.hasError != 0
    hasRecursiveError := input.hasRecursiveError != 0
  } with
  | .keep => ⟨0⟩
  | .rollback => ⟨1⟩

end ParserProofs.Runtime.InferredFunctionReturnProbe
