import ParserProofs.DelegatedPropertyPlanning

namespace ParserProofs.Runtime.LazyDelegateArguments

structure Input where
  modeFlags : ByteArray

structure Result where
  lockSlot : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (ParserProofs.LazyDelegateArguments.lockSlot (input.modeFlags.toList.map (· == 1)))⟩

end ParserProofs.Runtime.LazyDelegateArguments
