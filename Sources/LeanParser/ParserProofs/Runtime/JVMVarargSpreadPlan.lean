import ParserProofs.JVMVarargElement

namespace ParserProofs.Runtime.JVMVarargSpreadPlan

open ParserProofs.JVMVarargElement

structure Input where
  spread : UInt8
  componentIsReference : UInt8

structure Result where
  copyArray : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let representation : ArrayRepresentation :=
    if input.componentIsReference != 0 then .reference else .primitive
  ⟨if spreadNeedsCopy (input.spread != 0) representation then 1 else 0⟩

end ParserProofs.Runtime.JVMVarargSpreadPlan
