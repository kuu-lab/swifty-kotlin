import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Runtime.JVMVarargSpreadPlan

open ParserProofs.JVMVarargElement

structure Input where
  spread : Bool
  componentIsReference : Bool

structure Result where
  copyArray : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let representation : ArrayRepresentation :=
    if input.componentIsReference then .reference else .primitive
  ⟨spreadNeedsCopy input.spread representation⟩

end ParserProofs.Runtime.JVMVarargSpreadPlan
