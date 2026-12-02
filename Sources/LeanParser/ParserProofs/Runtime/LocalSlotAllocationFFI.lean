import ParserProofs.LocalSlotAllocation

set_option warningAsError true

namespace ParserProofs.Runtime.LocalSlotAllocationFFI

open ParserProofs

/-- Per-step allocation decision: the new next free slot, or UINT64_MAX when the
    width is zero or the allocation would exceed the JVM limit. -/
@[export kswiftk_lean_local_slot_allocate]
def allocate (nextSlot width : UInt64) : UInt64 :=
  match allocateStep nextSlot.toNat width.toNat with
  | none => 18446744073709551615
  | some (_, next) => UInt64.ofNat next

end ParserProofs.Runtime.LocalSlotAllocationFFI
