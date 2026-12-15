import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.Runtime.PositionalParameterIndex

structure Input where
  parameterCount : UInt64
  argumentIndex : UInt64
  firstVararg : Option UInt64

structure Result where
  slot : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let index := positionalParameterIndex input.parameterCount.toNat input.argumentIndex.toNat
    (input.firstVararg.map UInt64.toNat)
  match index with
  | none => ⟨0⟩
  | some selected => ⟨if selected == input.argumentIndex.toNat then 1 else 2⟩

end ParserProofs.Runtime.PositionalParameterIndex
