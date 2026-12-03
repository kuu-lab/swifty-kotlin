import ParserProofs.LubNullability

set_option warningAsError true

namespace ParserProofs.Runtime.LubNullabilityFFI

open ParserProofs

/-- Input bits: 0 anyMarked, 1 anyCapable, 2 baseCapable.
    Output: 1 wrap nullable, 0 plain. -/
@[export kswiftk_lean_lub_nullability_decide]
def decide (flags : UInt64) : UInt64 :=
  match lubWrapDecision
      (flags % 2 == 1) ((flags / 2) % 2 == 1) ((flags / 4) % 2 == 1) with
  | .plain => 0
  | .wrapped => 1

end ParserProofs.Runtime.LubNullabilityFFI
