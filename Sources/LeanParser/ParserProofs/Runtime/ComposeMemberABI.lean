import ParserProofs.AndroidDIPlugins

namespace ParserProofs.Runtime.ComposeMemberABI

structure Input where
  sourceParamCount : UInt64
  valueParamCount : UInt64
  maskCount : UInt64
  hasDefault : UInt8
  isStatic : UInt8
  isSuspend : UInt8
  hasAnnotation : UInt8
  hasComposer : UInt8
  masksAreInt : UInt8

structure Result where
  valid : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if ParserProofs.composeMemberABI input.sourceParamCount.toNat input.valueParamCount.toNat
      input.maskCount.toNat (input.hasDefault != 0) (input.isStatic != 0) (input.isSuspend != 0)
      (input.hasAnnotation != 0) (input.hasComposer != 0) (input.masksAreInt != 0) then 1 else 0⟩

end ParserProofs.Runtime.ComposeMemberABI
