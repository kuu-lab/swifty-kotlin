import ParserProofs.CaptureVariance

set_option warningAsError true

namespace ParserProofs.Runtime.CaptureVarianceFFI

open ParserProofs

/-- Input: outer tag in low 2 bits (0 invariant, 1 out, 2 in), inner tag in
    bits 2-3. Output: composed variance tag with the same encoding. -/
@[export kswiftk_lean_capture_variance_compose]
def compose (flags : UInt64) : UInt64 :=
  let decode (tag : UInt64) : CaptureVariance :=
    match tag with
    | 1 => .out
    | 2 => .input
    | _ => .invariant
  let encode (v : CaptureVariance) : UInt64 :=
    match v with
    | .invariant => 0
    | .out => 1
    | .input => 2
  encode (composeVariance (decode (flags % 4)) (decode ((flags / 4) % 4)))

end ParserProofs.Runtime.CaptureVarianceFFI
