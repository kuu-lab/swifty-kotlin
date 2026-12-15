import ParserProofs.AndroidDIPlugins

namespace ParserProofs.Runtime.ComposeMemberABI

structure Input where
  sourceParamCount : UInt64
  valueParamCount : UInt64
  maskCount : UInt64
  hasDefault : Bool
  isStatic : Bool
  isSuspend : Bool
  hasAnnotation : Bool
  hasComposer : Bool
  masksAreInt : Bool

structure Result where
  valid : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.composeMemberABI input.sourceParamCount.toNat input.valueParamCount.toNat
      input.maskCount.toNat input.hasDefault input.isStatic input.isSuspend
      input.hasAnnotation input.hasComposer input.masksAreInt⟩

end ParserProofs.Runtime.ComposeMemberABI
