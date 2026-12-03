/-
Record-shaped closure capture decision for the generated scalar binding.
-/
import ParserProofs.ClosureCapturePlan

namespace ParserProofs.Runtime.ClosureCapturePlan

structure CaptureScalarInput where
  captureCount : UInt16
  captureIndex : UInt16

structure CaptureScalarResult where
  encoded : UInt64

def run (input : CaptureScalarInput) : CaptureScalarResult :=
  ⟨ParserProofs.encodeCaptureDecision {
    captureCount := input.captureCount.toNat
    captureIndex := input.captureIndex.toNat
  }⟩

end ParserProofs.Runtime.ClosureCapturePlan
