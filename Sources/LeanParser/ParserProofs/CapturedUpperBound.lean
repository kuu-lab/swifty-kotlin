import ParserProofs.CaptureVariance

namespace ParserProofs.CapturedUpperBound

structure Frame where
  position : CaptureVariance
  invalidProjection : Bool := false
  containsParameter : Bool := false
  permitsApproximation : Bool := true

def Frame.recordOccurrence (frame : Frame) : Frame :=
  { frame with
    containsParameter := true
    permitsApproximation := frame.permitsApproximation && (match frame.position with
      | .out => true
      | _ => false) }

def Frame.canApproximate (frame : Frame) : Bool :=
  !frame.containsParameter || frame.permitsApproximation

def Frame.includeChild (parent child : Frame) : Frame :=
  { parent with
    containsParameter := parent.containsParameter || child.containsParameter
    permitsApproximation :=
      parent.permitsApproximation && !child.invalidProjection && child.canApproximate }

theorem withoutOccurrence (frame : Frame) (absent : frame.containsParameter = false) :
    frame.canApproximate = true := by
  simp [Frame.canApproximate, absent]

theorem occurrenceRequiresCovariance (position : CaptureVariance) :
    (Frame.recordOccurrence { position }).canApproximate =
      (match position with | .out => true | _ => false) := by
  cases position <;> rfl

theorem invalidProjectionBlocksParentWithOccurrence (parent child : Frame)
    (invalid : child.invalidProjection = true)
    (present : (parent.containsParameter || child.containsParameter) = true) :
    (parent.includeChild child).canApproximate = false := by
  simp [Frame.canApproximate, Frame.includeChild, invalid, present]

end ParserProofs.CapturedUpperBound
