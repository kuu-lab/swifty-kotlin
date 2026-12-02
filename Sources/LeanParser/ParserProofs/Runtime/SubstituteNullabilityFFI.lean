import ParserProofs.SubstituteNullability

set_option warningAsError true

namespace ParserProofs.Runtime.SubstituteNullabilityFFI

open ParserProofs

/-- Input bits: 0 hasCapture, 1 hasEntry, 2-3 param nullability
    (0 nullable, 1 platform, 2 nonNull), bit 4 concreteNullable.
    Output: 0 original, 1 wrapNullable, 2 useConcretePlain,
    3 adjustToPlatform, 4 useConcreteNonNull. -/
@[export kswiftk_lean_substitute_nullability_decide]
def decide (flags : UInt64) : UInt64 :=
  let nullability : ParamNullability :=
    match (flags / 4) % 4 with
    | 0 => .nullable
    | 1 => .platformType
    | _ => .nonNull
  match substituteDecision
      (flags % 2 == 1) ((flags / 2) % 2 == 1)
      nullability ((flags / 16) % 2 == 1) with
  | .original => 0
  | .wrapNullable => 1
  | .useConcretePlain => 2
  | .adjustToPlatform => 3
  | .useConcreteNonNull => 4

end ParserProofs.Runtime.SubstituteNullabilityFFI
