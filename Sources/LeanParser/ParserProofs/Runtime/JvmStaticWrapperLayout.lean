import ParserProofs.JvmStaticLowering

namespace ParserProofs.Runtime.JvmStaticWrapperLayout

structure Input where
  parameterCount : UInt64
  valueParameterCount : UInt64
  returnsUnit : UInt8

structure Result where
  parameterOffset : UInt8
  returnsValue : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let layout := ParserProofs.JvmStaticLowering.wrapperLayout
    input.parameterCount.toNat input.valueParameterCount.toNat (input.returnsUnit != 0)
  ⟨layout.parameterOffset, if layout.returnsValue then 1 else 0⟩

end ParserProofs.Runtime.JvmStaticWrapperLayout
