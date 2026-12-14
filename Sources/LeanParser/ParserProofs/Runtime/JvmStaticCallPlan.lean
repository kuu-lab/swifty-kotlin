import ParserProofs.JvmStaticLowering

namespace ParserProofs.Runtime.JvmStaticCallPlan

structure Input where
  isVirtual : UInt8
  dropsReceiver : UInt8
  hasArguments : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  isSuperCall : UInt8
  hasQualifiedSuperType : UInt8

structure Result where
  argumentOffset : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  isSuperCall : UInt8
  hasQualifiedSuperType : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let plan := ParserProofs.JvmStaticLowering.callPlan
    (input.isVirtual != 0) (input.dropsReceiver != 0) (input.hasArguments != 0)
    ⟨input.canThrow != 0, input.hasThrownResult != 0, input.isSuperCall != 0,
     input.hasQualifiedSuperType != 0⟩
  ⟨plan.argumentOffset, if plan.metadata.canThrow then 1 else 0,
   if plan.metadata.hasThrownResult then 1 else 0, if plan.metadata.isSuperCall then 1 else 0,
   if plan.metadata.hasQualifiedSuperType then 1 else 0⟩

end ParserProofs.Runtime.JvmStaticCallPlan
