import ParserProofs.InferredFunctionReturns

namespace ParserProofs.Runtime.InferredFunctionReturnStart

open ParserProofs.InferredFunctionReturns

structure Input where
  isRegistered : UInt8
  isChecked : UInt8
  isChecking : UInt8
  isDeferred : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match chooseStart {
    isRegistered := input.isRegistered != 0
    isChecked := input.isChecked != 0
    isChecking := input.isChecking != 0
    isDeferred := input.isDeferred != 0
  } with
  | .skip => ⟨0⟩
  | .eager => ⟨1⟩

end ParserProofs.Runtime.InferredFunctionReturnStart
