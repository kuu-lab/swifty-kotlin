import ParserProofs.DefaultMaskLayout

namespace ParserProofs.Runtime.JVMDefaultMethodLayout

structure Input where
  parameterCount : UInt64
  parameterSlots : UInt64
  valueParameterCount : UInt64
  hasReceiver : UInt64
  hasContinuation : UInt64

structure Result where
  valid : UInt64
  parameterStart : UInt64
  maskStart : UInt64
  markerIndex : UInt64

-- @describe word
def run (input : Input) : Result :=
  let receiverCount : Nat := if input.hasReceiver == 0 then 0 else 1
  let continuationSlots : Nat := if input.hasContinuation == 0 then 0 else 1
  let maskCount := ParserProofs.maskWordCount input.valueParameterCount.toNat
  let maskStart := receiverCount + input.parameterCount.toNat
  let slots := receiverCount + input.parameterSlots.toNat + continuationSlots + maskCount + 1
  ⟨if slots ≤ 255 then 1 else 0, receiverCount.toUInt64, maskStart.toUInt64,
    (maskStart + maskCount).toUInt64⟩

end ParserProofs.Runtime.JVMDefaultMethodLayout
