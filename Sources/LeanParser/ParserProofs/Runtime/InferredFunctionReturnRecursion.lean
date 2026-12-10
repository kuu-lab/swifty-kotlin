import ParserProofs.InferredFunctionReturns

namespace ParserProofs.Runtime.InferredFunctionReturnRecursion

open ParserProofs.InferredFunctionReturns

structure Input where
  isRegistered : UInt8
  isChecking : UInt8
  hasDuplicateDiagnostic : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match chooseRecursion {
    isRegistered := input.isRegistered != 0
    isChecking := input.isChecking != 0
    hasDuplicateDiagnostic := input.hasDuplicateDiagnostic != 0
  } with
  | .inactive => ⟨0⟩
  | .deferOnly => ⟨1⟩
  | .deferAndDiagnose => ⟨2⟩

end ParserProofs.Runtime.InferredFunctionReturnRecursion
