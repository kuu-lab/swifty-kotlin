import ParserProofs.JvmStaticLowering

namespace ParserProofs.Runtime.JvmStaticWrapperLayout

structure Input where
  parameterCount : UInt64
  valueParameterCount : UInt64
  returnsUnit : Bool

structure Result where
  parameterOffset : UInt8
  returnsValue : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let layout := ParserProofs.JvmStaticLowering.wrapperLayout
    input.parameterCount.toNat input.valueParameterCount.toNat input.returnsUnit
  ⟨layout.parameterOffset, layout.returnsValue⟩

end ParserProofs.Runtime.JvmStaticWrapperLayout
