import ParserProofs.LambdaReturnTypeOverload

namespace ParserProofs.Runtime.LambdaReturnTypeProbe

structure Input where
  viableCount : UInt64
  literalCount : UInt64
  literalIsInputOnly : UInt8
  allExternal : UInt8
  annotated : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.afterProbe input.viableCount.toNat input.literalCount.toNat
    (input.literalIsInputOnly != 0) (input.allExternal != 0) (input.annotated != 0) with
  | .resolveOriginal => ⟨0⟩
  | .resolveViableContextually => ⟨1⟩
  | .ambiguous => ⟨2⟩
  | .refine => ⟨3⟩

end ParserProofs.Runtime.LambdaReturnTypeProbe
