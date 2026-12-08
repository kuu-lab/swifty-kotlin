/-
Record-shaped closure capture decision for the generated word binding.
Counts and offsets are full-width words so layouts with 65536 or more
captures round-trip without packing losses.
-/
import ParserProofs.ClosureCapturePlan

namespace ParserProofs.Runtime.ClosureCapturePlan

structure CaptureScalarInput where
  captureCount : UInt64
  captureIndex : UInt64

structure CaptureScalarResult where
  slotCount : UInt64
  fieldOffset : UInt64
  valid : Bool

-- @describe word
def run (input : CaptureScalarInput) : CaptureScalarResult :=
  ⟨UInt64.ofNat (ParserProofs.slotCount input.captureCount.toNat),
   UInt64.ofNat (ParserProofs.fieldOffset input.captureIndex.toNat),
   ParserProofs.validIndex ⟨input.captureCount.toNat, input.captureIndex.toNat⟩⟩

end ParserProofs.Runtime.ClosureCapturePlan
