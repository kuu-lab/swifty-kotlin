/-
Record-shaped local slot allocation step for the generated word binding.
-/
import ParserProofs.LocalSlotAllocation

namespace ParserProofs.Runtime.LocalSlotAllocation

structure Input where
  nextSlot : UInt64
  width : UInt64

structure Result where
  next : UInt64

-- @describe word
def run (input : Input) : Result :=
  match allocateStep input.nextSlot.toNat input.width.toNat with
  | none => ⟨(18446744073709551615 : UInt64)⟩
  | some (_, next) => ⟨UInt64.ofNat next⟩

end ParserProofs.Runtime.LocalSlotAllocation
