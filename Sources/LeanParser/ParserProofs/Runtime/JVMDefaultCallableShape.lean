import ParserProofs.JVMDefaultCallableShape

namespace ParserProofs.Runtime.JVMDefaultCallableShape

structure Input where
  parameterCount : UInt64
  defaultParameterCount : UInt64
  hasDispatch : UInt8
  hasExtension : UInt8
  isSuspend : UInt8

structure Result where
  parameterStartPlusOne : UInt64

-- @describe word
def run (input : Input) : Result :=
  let start := ParserProofs.JVMDefaultCallableShape.parameterStart
    input.parameterCount.toNat input.defaultParameterCount.toNat
    (input.hasDispatch != 0) (input.hasExtension != 0) (input.isSuspend != 0)
  ⟨start.elim 0 (fun index => UInt64.ofNat (index + 1))⟩

end ParserProofs.Runtime.JVMDefaultCallableShape
