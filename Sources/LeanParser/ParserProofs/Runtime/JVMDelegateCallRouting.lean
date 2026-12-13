/-
Record-shaped routing and ABI plan for JVM property delegate calls.
-/
import ParserProofs.JVMDelegateCallRouting

namespace ParserProofs.Runtime.JVMDelegateCallRouting

structure Input where
  propertyInterface : UInt64
  operation : UInt64
  mapAccessorsFacade : UInt64
  argumentCount : UInt64
  foreignAvailable : UInt64
  foreignExtension : UInt64
  foreignParameterCount : UInt64
  foreignResultIsUnit : UInt64
  referenceAvailable : UInt64
  referenceParameterCount : UInt64
  referenceResultIsUnit : UInt64

structure Result where
  route : UInt64
  prependDelegate : UInt64
  exactArity : UInt64
  abiArgumentCount : UInt64
  result : UInt64

def encodeRoute : ParserProofs.JVMDelegateCallRoute → UInt64
  | .unsupported => 0
  | .interfaceGet => 1
  | .interfaceSet => 2
  | .mapGet => 3
  | .mapSet => 4
  | .foreignMethod => 5
  | .functionReference => 6
  | .invalidForeignArity => 7
  | .invalidMapSetterArity => 8

def encodeResult : ParserProofs.JVMDelegateCallResult → UInt64
  | .none => 0
  | .value => 1
  | .ignoredValue => 2

-- @describe word
def run (input : Input) : Result :=
  let plan := ParserProofs.jvmDelegateCallPlan {
    propertyInterface := input.propertyInterface.toNat
    operation := input.operation.toNat
    mapAccessorsFacade := input.mapAccessorsFacade != 0
    argumentCount := input.argumentCount.toNat
    foreignAvailable := input.foreignAvailable != 0
    foreignExtension := input.foreignExtension != 0
    foreignParameterCount := input.foreignParameterCount.toNat
    foreignResultIsUnit := input.foreignResultIsUnit != 0
    referenceAvailable := input.referenceAvailable != 0
    referenceParameterCount := input.referenceParameterCount.toNat
    referenceResultIsUnit := input.referenceResultIsUnit != 0
  }
  ⟨encodeRoute plan.route, if plan.prependDelegate then 1 else 0,
    if plan.exactArity then 1 else 0, UInt64.ofNat plan.abiArgumentCount,
    encodeResult plan.result⟩

end ParserProofs.Runtime.JVMDelegateCallRouting
