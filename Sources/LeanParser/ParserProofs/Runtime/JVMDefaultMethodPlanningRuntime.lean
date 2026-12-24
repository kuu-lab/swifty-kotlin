import ParserProofs.NativeLinker

namespace ParserProofs.Runtime.JVMClasspathDefault

structure ScanInput where
  -- UTF-8 name, owner, physical parameter descriptors, result descriptor.
  bytes : ByteArray
  nameSize : UInt64
  ownerSize : UInt64
  parameterSize : UInt64
  physicalCount : UInt64
  valueCount : UInt64
  leadingCount : UInt64
  isStatic : Bool
  isSuspend : Bool
  hasContext : Bool
  hasDefault : Bool

structure ScanResult where
  nameSize : UInt64
  signature : Array UInt64

-- @describe word ParserProofs.Runtime.JVMClasspathDefault.run
def run (input : ScanInput) : ScanResult := Id.run do
  let continuationCount := if input.isSuspend then 1 else 0
  if (input.isSuspend && !input.isStatic) || input.hasContext || !input.hasDefault ||
      input.physicalCount.toNat != input.valueCount.toNat + input.leadingCount.toNat + continuationCount then
    return ⟨0, #[]⟩
  let owner := input.nameSize.toNat
  let params := owner + input.ownerSize.toNat
  let result := params + input.parameterSize.toNat
  if result >= input.bytes.size || input.physicalCount > input.parameterSize then
    return ⟨0, #[]⟩
  if input.isSuspend then
    let continuation := "Lkotlin/coroutines/Continuation;".toUTF8
    if input.parameterSize.toNat < continuation.size ||
        input.bytes.extract (result - continuation.size) result != continuation ||
        input.bytes.extract result input.bytes.size != "Ljava/lang/Object;".toUTF8 then
      return ⟨0, #[]⟩
  let name := input.bytes.extract 0 owner ++ "$default".toUTF8
  let dispatch := if input.isStatic then ByteArray.empty else
    "L".toUTF8 ++ input.bytes.extract owner params ++ ";".toUTF8
  let masks := ByteArray.mk (Array.replicate (maskWordCount input.valueCount.toNat) 73)
  let descriptor := "(".toUTF8 ++ dispatch ++ input.bytes.extract params result ++ masks ++
    "Ljava/lang/Object;)".toUTF8 ++ input.bytes.extract result input.bytes.size
  return ⟨name.size.toUInt64, (name ++ descriptor).data.map UInt8.toUInt64⟩

end ParserProofs.Runtime.JVMClasspathDefault

namespace ParserProofs.Runtime.JVMClasspathDefaultMatch

structure ScanInput where
  -- Static, name equality and descriptor equality, in classfile order.
  facts : ByteArray

structure ScanResult where
  indexPlusOne : UInt64

-- @describe word ParserProofs.Runtime.JVMClasspathDefaultMatch.run
def run (input : ScanInput) : ScanResult := Id.run do
  if input.facts.size % 3 != 0 then return ⟨0⟩
  for i in [:input.facts.size / 3] do
    if input.facts[3*i]! == 1 && input.facts[3*i+1]! == 1 && input.facts[3*i+2]! == 1 then
      return ⟨i.toUInt64 + 1⟩
  return ⟨0⟩

end ParserProofs.Runtime.JVMClasspathDefaultMatch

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

-- @describe word ParserProofs.Runtime.JVMDefaultMethodLayout.run
def run (input : Input) : Result :=
  let receiverCount : Nat := if input.hasReceiver then 1 else 0
  let continuationSlots : Nat := if input.hasContinuation then 1 else 0
  let maskCount := ParserProofs.maskWordCount input.valueParameterCount.toNat
  let maskStart := receiverCount + input.parameterCount.toNat
  let slots := receiverCount + input.parameterSlots.toNat + continuationSlots + maskCount + 1
  ⟨slots ≤ 255, receiverCount.toUInt64, maskStart.toUInt64,
    (maskStart + maskCount).toUInt64⟩

end ParserProofs.Runtime.JVMDefaultMethodLayout
