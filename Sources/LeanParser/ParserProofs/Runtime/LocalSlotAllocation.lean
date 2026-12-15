import ParserProofs.LocalSlotAllocation

namespace ParserProofs.Runtime.LocalSlotAllocation

structure Input where
  nextSlot : UInt64
  width : UInt64

structure Result where
  next : Option Nat

-- @describe word
def run (input : Input) : Result :=
  ⟨(allocateStep input.nextSlot.toNat input.width.toNat).map Prod.snd⟩

end ParserProofs.Runtime.LocalSlotAllocation
