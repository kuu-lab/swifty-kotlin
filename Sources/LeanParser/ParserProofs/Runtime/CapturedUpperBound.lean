import ParserProofs.CapturedUpperBound
import ParserProofs.Runtime.CaptureVariance

namespace ParserProofs.Runtime.CapturedUpperBound

open ParserProofs (CaptureVariance composeVariance)
open ParserProofs.CapturedUpperBound (Frame)

/-- The root is implicit. Tags 0–2 open a child with its edge variance, tag 3 opens
    an invalid projection, tag 4 records a parameter occurrence, and tag 5 closes a child. -/
def evaluate (bytes : ByteArray) (position : CaptureVariance) : Option Bool := do
  let mut current : Frame := { position }
  let mut parents : List Frame := []
  for tag in bytes do
    match tag.toNat with
    | 0 | 1 | 2 | 3 =>
      let edge :=
        if tag == 3 then .out else ParserProofs.Runtime.CaptureVariance.decodeTag tag
      parents := current :: parents
      current := { position := composeVariance current.position edge, invalidProjection := tag == 3 }
    | 4 => current := current.recordOccurrence
    | 5 =>
      let parent :: rest := parents | none
      current := parent.includeChild current
      parents := rest
    | _ => none
  if parents.isEmpty then some current.canApproximate else none

@[export kswiftk_lean_evaluate_captured_upper_bound]
def evaluateExport (bytes : ByteArray) (position : UInt8) : UInt8 :=
  match evaluate bytes (ParserProofs.Runtime.CaptureVariance.decodeTag position) with
  | some true => 1
  | some false => 0
  | none => 2

end ParserProofs.Runtime.CapturedUpperBound
