import ParserProofs.LambdaReturnTypeOverload

namespace ParserProofs.Runtime.LambdaReturnTypeStart

structure Input where
  blocked : UInt8
  annotated : UInt8
  unresolvedImplicitParameter : UInt8
  inputOnly : UInt8
  functionParameterCount : UInt64
  functionArgumentCount : UInt64

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.start (input.blocked != 0) (input.annotated != 0)
    (input.unresolvedImplicitParameter != 0) (input.inputOnly != 0)
    input.functionParameterCount.toNat input.functionArgumentCount.toNat with
  | .resolveContextually => ⟨0⟩
  | .ambiguous => ⟨1⟩
  | .probe => ⟨2⟩

end ParserProofs.Runtime.LambdaReturnTypeStart
