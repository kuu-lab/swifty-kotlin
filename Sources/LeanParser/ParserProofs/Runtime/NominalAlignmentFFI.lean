import ParserProofs.NominalAlignment

set_option warningAsError true

namespace ParserProofs.Runtime.NominalAlignmentFFI

open ParserProofs

/-- Input bits: 0 nullabilityOk, 1 sameSymbol, 2 reachable.
    Output: 0 reject, 1 direct, 2 lifted. -/
@[export kswiftk_lean_nominal_alignment_decide]
def decide (flags : UInt64) : UInt64 :=
  let bit (n : UInt64) := (flags / n) % 2 == 1
  match alignNominal (bit 1) (bit 2) (bit 4) with
  | .reject => 0
  | .direct => 1
  | .lifted => 2

end ParserProofs.Runtime.NominalAlignmentFFI
