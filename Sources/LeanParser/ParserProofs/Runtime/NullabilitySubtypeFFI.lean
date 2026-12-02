import ParserProofs.NullabilitySubtype

set_option warningAsError true

namespace ParserProofs.Runtime.NullabilitySubtypeFFI

open ParserProofs

/-- Input bits 0-1: lhs nullability (0 nonNull, 1 nullable, 2 platform);
    bits 2-3: rhs nullability, same encoding. Output: 1 subtype, 0 not. -/
@[export kswiftk_lean_nullability_subtype_decide]
def decide (flags : UInt64) : UInt64 :=
  let decode (tag : UInt64) : Nullability :=
    match tag with
    | 0 => .nonNull
    | 1 => .nullable
    | _ => .platformType
  if nullabilitySubtype (decode (flags % 4)) (decode ((flags / 4) % 4)) then 1 else 0

end ParserProofs.Runtime.NullabilitySubtypeFFI
