import ParserProofs.PropertyStubCreatePlan

namespace ParserProofs.Runtime.PropertyStubCreatePlan

structure PlanInput where
  isLocal : UInt8
  ownerKind : UInt8
  hasExtensionReceiver : UInt8
  isMutable : UInt8
  wrapperAvailable : UInt8
  hasDelegateValue : UInt8

structure PlanResult where
  tag : UInt16

-- @describe scalar
def run (input : PlanInput) : PlanResult :=
  let decision := ParserProofs.PropertyStubCreatePlan.decide {
    isLocal := input.isLocal != 0
    ownerKind := input.ownerKind
    hasExtensionReceiver := input.hasExtensionReceiver != 0
    isMutable := input.isMutable != 0
    wrapperAvailable := input.wrapperAvailable != 0
    hasDelegateValue := input.hasDelegateValue != 0
  }
  ⟨ParserProofs.PropertyStubCreatePlan.encode decision⟩

end ParserProofs.Runtime.PropertyStubCreatePlan
