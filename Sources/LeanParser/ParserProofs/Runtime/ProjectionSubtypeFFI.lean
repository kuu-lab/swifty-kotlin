import ParserProofs.ProjectionSubtype

set_option warningAsError true

namespace ParserProofs.Runtime.ProjectionSubtypeFFI

open ParserProofs

/-- Input bits 0-2: lhs kind (0 invariant, 1 out, 2 in, 3 star, 4 invalid);
    bits 3-5: rhs kind, same encoding; bit 6: oracle forward; bit 7: backward.
    Output: 1 accepted, 0 rejected. -/
@[export kswiftk_lean_projection_subtype_decide]
def decide (flags : UInt64) : UInt64 :=
  let decode (tag : UInt64) : ProjectionKind :=
    match tag with
    | 0 => .invariant
    | 1 => .out
    | 2 => .input
    | 3 => .star
    | _ => .invalid
  let lhs := decode (flags % 8)
  let rhs := decode ((flags / 8) % 8)
  let oracle : ProjectionOracle := ⟨(flags / 64) % 2 == 1, (flags / 128) % 2 == 1⟩
  if projectionSubtype lhs rhs oracle then 1 else 0

end ParserProofs.Runtime.ProjectionSubtypeFFI
