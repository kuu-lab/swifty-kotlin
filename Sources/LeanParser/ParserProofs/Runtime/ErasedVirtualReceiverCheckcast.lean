import ParserProofs.ErasedVirtualReceiver

set_option warningAsError true

namespace ParserProofs.Runtime.ErasedVirtualReceiverCheckcast

structure Input where
  hasName : UInt8
  isEnum : UInt8
  isInterface : UInt8
  isSynthetic : UInt8
  erasureCoversOwner : UInt8

structure Result where
  needed : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if ErasedVirtualReceiver.needsCheckcast
    (input.hasName != 0) (input.isEnum != 0) (input.isInterface != 0)
    (input.isSynthetic != 0) (input.erasureCoversOwner != 0) then 1 else 0⟩

end ParserProofs.Runtime.ErasedVirtualReceiverCheckcast
