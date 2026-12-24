/-
Record-shaped routing and ABI plan for JVM property delegate calls.
-/
import ParserProofs.JVMMemberCallRoutingPlans

namespace ParserProofs.Runtime.JVMDelegateCallRouting

structure Input where
  propertyInterface : UInt64
  operation : UInt64
  mapAccessorsFacade : Bool
  argumentCount : UInt64
  foreignAvailable : Bool
  foreignExtension : Bool
  foreignParameterCount : UInt64
  foreignResultIsUnit : Bool
  referenceAvailable : Bool
  referenceParameterCount : UInt64
  referenceResultIsUnit : Bool

structure Result where
  route : ParserProofs.JVMDelegateCallRoute
  prependDelegate : Bool
  exactArity : Bool
  abiArgumentCount : UInt64
  result : ParserProofs.JVMDelegateCallResult

-- @describe word
def run (input : Input) : Result :=
  let plan := ParserProofs.jvmDelegateCallPlan {
    propertyInterface := input.propertyInterface.toNat
    operation := input.operation.toNat
    mapAccessorsFacade := input.mapAccessorsFacade
    argumentCount := input.argumentCount.toNat
    foreignAvailable := input.foreignAvailable
    foreignExtension := input.foreignExtension
    foreignParameterCount := input.foreignParameterCount.toNat
    foreignResultIsUnit := input.foreignResultIsUnit
    referenceAvailable := input.referenceAvailable
    referenceParameterCount := input.referenceParameterCount.toNat
    referenceResultIsUnit := input.referenceResultIsUnit
  }
  ⟨plan.route, plan.prependDelegate, plan.exactArity, UInt64.ofNat plan.abiArgumentCount, plan.result⟩

end ParserProofs.Runtime.JVMDelegateCallRouting
