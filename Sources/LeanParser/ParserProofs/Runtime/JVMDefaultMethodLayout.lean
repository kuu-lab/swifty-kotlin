import ParserProofs.NativeLinker

namespace ParserProofs.Runtime.JVMDefaultMethodLayout

structure Input where
  parameterCount : UInt64
  parameterSlots : UInt64
  valueParameterCount : UInt64
  hasReceiver : Bool
  hasContinuation : Bool

structure Result where
  valid : Bool
  parameterStart : UInt64
  maskStart : UInt64
  markerIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  let receiverCount : Nat := if input.hasReceiver then 1 else 0
  let continuationSlots : Nat := if input.hasContinuation then 1 else 0
  let maskCount := ParserProofs.maskWordCount input.valueParameterCount.toNat
  let maskStart := receiverCount + input.parameterCount.toNat
  let slots := receiverCount + input.parameterSlots.toNat + continuationSlots + maskCount + 1
  ⟨slots ≤ 255, receiverCount.toUInt64, maskStart.toUInt64,
    (maskStart + maskCount).toUInt64⟩

end ParserProofs.Runtime.JVMDefaultMethodLayout
