import ParserProofs.JvmStaticLowering

namespace ParserProofs.Runtime.JvmStaticCallPlan

structure Input where
  isVirtual : Bool
  dropsReceiver : Bool
  hasArguments : Bool
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool

structure Result where
  argumentOffset : UInt8
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let plan := ParserProofs.JvmStaticLowering.callPlan
    input.isVirtual input.dropsReceiver input.hasArguments
    ⟨input.canThrow, input.hasThrownResult, input.isSuperCall,
     input.hasQualifiedSuperType⟩
  ⟨plan.argumentOffset, plan.metadata.canThrow,
   plan.metadata.hasThrownResult, plan.metadata.isSuperCall,
   plan.metadata.hasQualifiedSuperType⟩

end ParserProofs.Runtime.JvmStaticCallPlan
