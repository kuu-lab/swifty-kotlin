/-
Record-shaped capture-variance composition for the generated scalar binding.
-/
import ParserProofs.CaptureVariance

namespace ParserProofs.Runtime.CaptureVariance

structure ComposeInput where
  outer : UInt8
  inner : UInt8

structure ComposeResult where
  tag : UInt8

/-- Legacy tag decoding: 1 is out, 2 is in, everything else (including the
    legacy invalid 3) is invariant. -/
private def decodeTag (tag : UInt8) : ParserProofs.CaptureVariance :=
  match tag.toNat with
  | 1 => .out
  | 2 => .input
  | _ => .invariant

private def encodeTag : ParserProofs.CaptureVariance → UInt8
  | .invariant => 0
  | .out => 1
  | .input => 2

-- @describe scalar
def run (input : ComposeInput) : ComposeResult :=
  ⟨encodeTag (ParserProofs.composeVariance (decodeTag input.outer) (decodeTag input.inner))⟩

end ParserProofs.Runtime.CaptureVariance
